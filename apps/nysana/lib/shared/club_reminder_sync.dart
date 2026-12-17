import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_club/nysana_club.dart';

import '../l10n/generated/nysana_app_localizations.dart';
import 'club_calendar.dart';
import 'local_reminders.dart';
import 'preferences.dart';

/// Keeps the phone's club training reminders in step with the club
/// schedules: every launch and every return to the app reads the schedules
/// again (or the saved ones offline) and sets reminders an hour before each
/// training of the next two weeks. A cancellation reaches a member the next
/// time the app opens; until then an old reminder may still come.
///
/// A tap on a reminder opens the club page through [onOpen].
class ClubReminderSync extends ConsumerStatefulWidget {
  const ClubReminderSync({
    required this.child,
    required this.onOpen,
    super.key,
  });

  final Widget child;
  final void Function(String path) onOpen;

  @override
  ConsumerState<ClubReminderSync> createState() => _ClubReminderSyncState();
}

class _ClubReminderSyncState extends ConsumerState<ClubReminderSync> {
  late final AppLifecycleListener _life;
  StreamSubscription<String>? _taps;
  NysanaAppLocalizations? _l10n;
  String? _applied;
  String? _appliedEvents;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onResume: () => ref
        ..invalidate(myClubSchedulesProvider)
        ..invalidate(myClubEventsProvider),
    );
    final reminders = ref.read(reminderSchedulerProvider);
    _taps = reminders.taps.listen(_open);
    unawaited(
      reminders.launchPayload().then((p) {
        if (p != null) _open(p);
      }, onError: (Object _) {}),
    );
  }

  void _open(String path) {
    if (mounted && path.startsWith('/')) widget.onOpen(path);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final l10n = NysanaAppLocalizations.of(context);
    if (!identical(l10n, _l10n)) {
      _l10n = l10n;
      _applied = null;
      _appliedEvents = null;
      unawaited(_apply());
      unawaited(_applyEvents());
    }
  }

  @override
  void dispose() {
    _life.dispose();
    unawaited(_taps?.cancel());
    super.dispose();
  }

  Future<void> _apply() async {
    final l10n = _l10n;
    final schedules = ref.read(myClubSchedulesProvider).value;
    // Still loading, or the server failed with nothing saved: leave the
    // reminders the phone already has.
    if (l10n == null || schedules == null) return;
    final on = ref.read(clubRemindersEnabledProvider);
    final now = ref.read(clockProvider)();
    final plan = on
        ? planReminders(schedules.trainings, now)
        : const <PlannedReminder>[];
    final notices = [for (final r in plan) _notice(l10n, r)];
    // The same plan in the same language: nothing to do.
    final key = [
      l10n.localeName,
      for (final n in notices) '${n.id} ${n.fireAt} ${n.title} ${n.body}',
    ].join('\n');
    if (key == _applied) return;
    _applied = key;
    final reminders = ref.read(reminderSchedulerProvider);
    try {
      if (notices.isNotEmpty) {
        await askRemindersOnce(ref.read(sharedPreferencesProvider), reminders);
      }
      await reminders.replace(
        first: reminderIdBase,
        last: reminderIdBase + maxReminders - 1,
        notices: notices,
        channel: (id: 'club_trainings', name: l10n.clubReminderChannel),
      );
    } catch (_) {
      // A phone that refuses notifications: try again next time.
      _applied = null;
    }
  }

  /// Event reminders (T39): the evening before at 19:00 and an hour
  /// before, in their own id range; not for «Не иду» or cancelled events.
  Future<void> _applyEvents() async {
    final l10n = _l10n;
    final events = ref.read(myClubEventsProvider).value;
    if (l10n == null || events == null) return;
    final on = ref.read(clubRemindersEnabledProvider);
    final now = ref.read(clockProvider)();
    final plan = on
        ? planEventReminders(events.events, now)
        : const <EventReminder>[];
    final notices = [for (final r in plan) _eventNotice(l10n, r)];
    final key = [
      l10n.localeName,
      for (final n in notices) '${n.id} ${n.fireAt} ${n.title} ${n.body}',
    ].join('\n');
    if (key == _appliedEvents) return;
    _appliedEvents = key;
    final reminders = ref.read(reminderSchedulerProvider);
    try {
      if (notices.isNotEmpty) {
        await askRemindersOnce(ref.read(sharedPreferencesProvider), reminders);
      }
      await reminders.replace(
        first: eventReminderIdBase,
        last: eventReminderIdBase + maxEventReminders - 1,
        notices: notices,
        channel: (id: 'club_events', name: l10n.clubEventReminderChannel),
      );
    } catch (_) {
      _appliedEvents = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..listen(myClubSchedulesProvider, (_, _) => unawaited(_apply()))
      ..listen(myClubEventsProvider, (_, _) => unawaited(_applyEvents()))
      ..listen(clubRemindersEnabledProvider, (_, _) {
        unawaited(_apply());
        unawaited(_applyEvents());
      });
    return widget.child;
  }
}

String _hm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// «Тренировка клуба · Жебе» / «Сегодня в 19:00 · Манеж · Жамбы 30 м».
ReminderNotice _notice(NysanaAppLocalizations l10n, PlannedReminder r) {
  final s = r.session;
  final when = dayOf(s.start) == dayOf(r.fireAt)
      ? l10n.clubReminderToday(_hm(s.start))
      : l10n.clubReminderTomorrow(_hm(s.start));
  return ReminderNotice(
    id: r.id,
    fireAt: r.fireAt,
    title: l10n.clubReminderTitle(s.training.clubName ?? ''),
    body: [
      when,
      if (s.training.place.isNotEmpty) s.training.place,
      if (s.training.note.isNotEmpty) s.training.note,
    ].join(' · '),
    payload: '/training/club/${s.training.clubId}',
  );
}

/// «Кубок клуба · Жебе» / «Завтра в 10:00 · Манеж».
ReminderNotice _eventNotice(NysanaAppLocalizations l10n, EventReminder r) {
  final e = r.event;
  final when = dayOf(e.startsAt) == dayOf(r.fireAt)
      ? l10n.clubReminderToday(_hm(e.startsAt))
      : l10n.clubReminderTomorrow(_hm(e.startsAt));
  return ReminderNotice(
    id: r.id,
    fireAt: r.fireAt,
    title: l10n.clubEventReminderTitle(e.title, e.clubName ?? ''),
    body: [when, if (e.place.isNotEmpty) e.place].join(' · '),
    payload: '/training/club/${e.clubId}/event/${e.id}',
  );
}
