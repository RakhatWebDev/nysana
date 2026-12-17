// The weekly summary as a reminder the phone shows by itself (pilot prep
// part 4): Monday 9:00, one line about the week before. No push server: the
// phone sets the notice in advance and sets it again whenever the diary
// changes or the app comes back, so its text follows the latest training.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

/// The notice for the week before [fireAt], or `null` when that week has no
/// arrow (then nothing is shown: no reproach for a quiet week).
ReminderNotice? weeklySummaryNotice(
  NysanaAppLocalizations l10n,
  List<TrainingSessionView> sessions,
  DateTime fireAt,
) {
  final week = computeWeekSummary(
    sessions,
    at: fireAt.subtract(const Duration(days: 1)),
  );
  if (week.isEmpty) return null;
  final top = week.top;
  final body = [
    l10n.weeklySummaryBody(l10n.trainingArrows(week.arrows)),
    if (top != null && top.current.percent != null)
      '${progressTitle(l10n, top.key)} ${weekPercentText(top)}',
  ].join(', ');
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

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: () => unawaited(_apply()));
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
    final fireAt = nextWeeklySummaryAt(ref.read(clockProvider)());
    final notice = on
        ? weeklySummaryNotice(l10n, [for (final s in sessions) s.view], fireAt)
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

  @override
  Widget build(BuildContext context) {
    ref
      ..listen(trainingSessionsProvider, (_, _) => unawaited(_apply()))
      ..listen(weeklySummaryEnabledProvider, (_, _) => unawaited(_apply()));
    return widget.child;
  }
}
