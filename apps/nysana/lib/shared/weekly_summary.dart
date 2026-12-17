// The weekly summary as a reminder the phone shows by itself (pilot prep
// part 4): Monday 9:00, one line about the week before. No push server: the
// phone sets the notice in advance and sets it again whenever the diary
// changes or the app comes back, so its text follows the latest training.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_competitions/nysana_competitions.dart'
    show BeatenRecord, BeatenRecordScope, competitionsRepositoryProvider;
import 'package:nysana_sync/nysana_sync.dart';

import '../l10n/generated/nysana_app_localizations.dart';
import 'club_calendar.dart' show clockProvider;
import 'local_reminders.dart';
import 'preferences.dart';
import 'training_diary.dart';
import 'training_names.dart';

/// The weekly summary's notification id. Taken ranges: club reminders
/// 41000–41059, club events 41100–41199.
const weeklySummaryId = 41200;

/// Whether the phone shows the weekly summary (on by default), under
/// `nysana.reminders.weekly`.
final weeklySummaryEnabledProvider =
    NotifierProvider<WeeklySummaryEnabled, bool>(
      WeeklySummaryEnabled.new,
      name: 'weeklySummaryEnabledProvider',
    );

class WeeklySummaryEnabled extends Notifier<bool> {
  static const storageKey = 'nysana.reminders.weekly';

  @override
  bool build() =>
      ref.watch(sharedPreferencesProvider).getBool(storageKey) ?? true;

  Future<void> select(bool on) async {
    state = on;
    try {
      await ref.read(sharedPreferencesProvider).setBool(storageKey, on);
    } catch (_) {
      // Kept for this session only.
    }
  }
}

/// Monday 00:00 to the next Monday 00:00 (phone time) of the week [at] is in.
({DateTime from, DateTime to}) weekWindow(DateTime at) {
  final start = weekOf(at.toLocal());
  return (from: start, to: DateTime(start.year, start.month, start.day + 7));
}

/// Records the signed-in person held and someone else beat this week (by
/// [clockProvider]), for the home screen's «Эта неделя». Empty for a guest
/// and when the server cannot be reached: the card is about the week.
final weekRecordsBeatenProvider =
    FutureProvider.autoDispose<List<BeatenRecord>>((ref) async {
      final w = weekWindow(ref.watch(clockProvider)());
      try {
        return await ref
            .watch(competitionsRepositoryProvider)
            .recordsBeaten(w.from, w.to);
      } catch (_) {
        return const <BeatenRecord>[];
      }
    }, name: 'weekRecordsBeatenProvider');

/// «Твой рекорд клуба «Жебе» побит: Жамбы 22 → 23».
String recordBeatenText(NysanaAppLocalizations l10n, BeatenRecord b) {
  final category = b.categoryName.resolve(l10n.localeName);
  return switch (b.scope) {
    BeatenRecordScope.country => l10n.recordBeatenCountry(
      category,
      b.total,
      b.beatenBy,
    ),
    BeatenRecordScope.club => l10n.recordBeatenClub(
      b.clubName ?? '',
      category,
      b.total,
      b.beatenBy,
    ),
  };
}

/// The first beaten record (country ones come first), and how many more;
/// `null` when none.
String? recordsBeatenLine(
  NysanaAppLocalizations l10n,
  List<BeatenRecord> beaten,
) {
  if (beaten.isEmpty) return null;
  final first = recordBeatenText(l10n, beaten.first);
  return beaten.length == 1
      ? first
      : l10n.recordsBeatenMore(first, beaten.length - 1);
}

/// The notice for the week before [fireAt], or `null` when that week has no
/// arrow and no record of the person was beaten (then nothing is shown: no
/// reproach for a quiet week). [beaten] — records beaten that week.
ReminderNotice? weeklySummaryNotice(
  NysanaAppLocalizations l10n,
  List<TrainingSessionView> sessions,
  DateTime fireAt, {
  List<BeatenRecord> beaten = const [],
}) {
  final week = computeWeekSummary(
    sessions,
    at: fireAt.subtract(const Duration(days: 1)),
  );
  final records = recordsBeatenLine(l10n, beaten);
  if (week.isEmpty && records == null) return null;
  final top = week.top;
  final training = week.isEmpty
      ? null
      : [
          l10n.weeklySummaryBody(l10n.trainingArrows(week.arrows)),
          if (top != null && top.current.percent != null)
            '${progressTitle(l10n, top.key)} ${weekPercentText(top)}',
        ].join(', ');
  final body = [?training, ?records].join('. ');
  return ReminderNotice(
    id: weeklySummaryId,
    fireAt: fireAt,
    title: l10n.weeklySummaryTitle,
    body: body,
    payload: '/training/progress',
  );
}

/// «58%», «58% (+4)», «58% (−2)».
String weekPercentText(WeekLine line) {
  final p = line.current.percent;
  if (p == null) return '';
  final d = line.delta;
  final delta = switch (d) {
    null => '',
    > 0 => ' (+$d)',
    < 0 => ' (\u2212${-d})',
    _ => ' (0)',
  };
  return '${p.round()}%$delta';
}

/// Keeps the Monday notice in step with the diary. A tap opens «Мой
/// прогресс» through the reminder tap handling of the app (see
/// `ClubReminderSync`, which opens any app path a notice carries).
class WeeklySummarySync extends ConsumerStatefulWidget {
  const WeeklySummarySync({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<WeeklySummarySync> createState() => _WeeklySummarySyncState();
}

class _WeeklySummarySyncState extends ConsumerState<WeeklySummarySync> {
  late final AppLifecycleListener _life;
  NysanaAppLocalizations? _l10n;
  String? _applied;

  /// Beaten records of the week before the notice, asked again after
  /// [_beatenFresh] or when the app comes back (not on every arrow).
  List<BeatenRecord> _beaten = const [];
  DateTime? _beatenFrom;
  DateTime? _beatenAsked;
  static const _beatenFresh = Duration(minutes: 10);

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onResume: () {
        _beatenAsked = null;
        unawaited(_apply());
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final l10n = NysanaAppLocalizations.of(context);
    if (!identical(l10n, _l10n)) {
      _l10n = l10n;
      _applied = null;
      unawaited(_apply());
    }
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  Future<void> _apply() async {
    final l10n = _l10n;
    final sessions = ref.read(trainingSessionsProvider).value;
    // Still loading: leave what the phone already has.
    if (l10n == null || sessions == null) return;
    final on = ref.read(weeklySummaryEnabledProvider);
    final now = ref.read(clockProvider)();
    final fireAt = nextWeeklySummaryAt(now);
    final beaten = on
        ? await _beatenBefore(fireAt, now)
        : const <BeatenRecord>[];
    if (!mounted) return;
    final notice = on
        ? weeklySummaryNotice(
            l10n,
            [for (final s in sessions) s.view],
            fireAt,
            beaten: beaten,
          )
        : null;
    final key = notice == null
        ? 'none'
        : '${l10n.localeName} ${notice.fireAt} ${notice.body}';
    if (key == _applied) return;
    _applied = key;
    final reminders = ref.read(reminderSchedulerProvider);
    try {
      if (notice != null) {
        await askRemindersOnce(ref.read(sharedPreferencesProvider), reminders);
      }
      await reminders.replace(
        first: weeklySummaryId,
        last: weeklySummaryId,
        notices: [?notice],
        channel: (id: 'weekly_summary', name: l10n.weeklySummaryChannel),
      );
    } catch (_) {
      // A phone that refuses notifications: try again next time.
      _applied = null;
    }
  }

  Future<List<BeatenRecord>> _beatenBefore(
    DateTime fireAt,
    DateTime now,
  ) async {
    final w = weekWindow(fireAt.subtract(const Duration(days: 1)));
    final asked = _beatenAsked;
    if (_beatenFrom == w.from &&
        asked != null &&
        now.difference(asked) < _beatenFresh) {
      return _beaten;
    }
    try {
      _beaten = await ref
          .read(competitionsRepositoryProvider)
          .recordsBeaten(w.from, w.to);
      _beatenFrom = w.from;
      _beatenAsked = now;
    } catch (_) {
      // No server: the summary goes without the line, asked again later.
      if (_beatenFrom != w.from) _beaten = const [];
    }
    return _beaten;
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..listen(trainingSessionsProvider, (_, _) => unawaited(_apply()))
      ..listen(weeklySummaryEnabledProvider, (_, _) => unawaited(_apply()));
    return widget.child;
  }
}
