// A personal, recalculated practice journey, not a sport rank or an
// official award. No separate scoring or duplicate journal database.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_sync/nysana_sync.dart';

import 'club_calendar.dart' show clockProvider;
import 'preferences.dart';
import 'training_diary.dart';

/// Day keys are UTC calendar dates built from local device dates, rather
/// than elapsed 24-hour intervals (which are wrong through DST changes).
DateTime journeyDay(DateTime instant) {
  final local = instant.toLocal();
  return DateTime.utc(local.year, local.month, local.day);
}

DateTime _monday(DateTime day) => day.subtract(Duration(days: day.weekday - 1));

/// Practice milestones count distinct *finished* practice days, not arrows,
/// sessions or wins. More arrows in one day cannot accelerate a level.
const journeyThresholds = [0, 1, 5, 15, 30, 60];

const journeyCoreTargets = {'jamby', 'qalqan', 'puta'};
const journeyTargetFamilies = {'jamby', 'qalqan', 'puta', 'orta_asia'};
String? journeyTargetFamily(String? key) => switch (key) {
  'qalqan_tr' || 'qalqan' => 'qalqan',
  'jamby' || 'puta' || 'orta_asia' => key,
  _ => null,
};

final class JourneyActivity {
  const JourneyActivity({
    required this.finishedAt,
    this.targets = const {},
    this.reflected = false,
  });

  final DateTime finishedAt;
  final Set<String> targets;
  final bool reflected;
}

/// Accept both self-recorded and club sessions, without representing them as
/// verified awards. Ignore active, deleted, excluded, empty or rejected rows.
JourneyActivity? journeyActivity(TrainingSessionView view) {
  final s = view.session;
  final ended = s.endedAt;
  if (ended == null ||
      ended.isBefore(s.startedAt) ||
      s.statsHidden ||
      s.rejected != null ||
      s.row.deleted)
    return null;
  var recorded = false;
  final targets = <String>{};
  for (final block in view.blocks) {
    if (block.row.deleted || block.row.rejected != null) continue;
    if (block.kind == BlockKind.count) {
      if (block.arrowCount > 0) recorded = true;
      continue;
    }
    final scored = block.ends.any(
      (e) =>
          !e.row.deleted &&
          e.row.rejected == null &&
          e.arrows > 0 &&
          ((e.hits != null && e.hits! >= 0 && e.hits! <= e.arrows) ||
              e.scores?.length == e.arrows),
    );
    if (!scored) continue;
    recorded = true;
    final family = journeyTargetFamily(block.disciplineKey);
    if (family != null && block.scoring != null) targets.add(family);
  }
  if (!recorded) return null;
  return JourneyActivity(
    finishedAt: ended,
    targets: targets,
    reflected: s.moodAfter != null,
  );
}

enum JourneyBadge {
  firstDay,
  fiveDays,
  fifteenDays,
  threeTargets,
  threeWeeks,
  reflection,
}

final class JourneySummary {
  const JourneySummary({
    required this.days,
    required this.level,
    required this.weekDays,
    required this.currentWeeks,
    required this.longestWeeks,
    required this.todayPracticed,
    required this.todayReflected,
    required this.reflectionDays,
    required this.targets,
  });

  final int days;

  /// Zero-based index into journeyThresholds (UI displays 1...6).
  final int level;
  final int weekDays;
  final int currentWeeks;
  final int longestWeeks;
  final bool todayPracticed;
  final bool todayReflected;
  final int reflectionDays;
  final Set<String> targets;

  int? get nextThreshold => level + 1 < journeyThresholds.length
      ? journeyThresholds[level + 1]
      : null;
  int get coreTargets => targets.intersection(journeyCoreTargets).length;

  double get levelFraction {
    final next = nextThreshold;
    if (next == null) return 1;
    final previous = journeyThresholds[level];
    return (days - previous) / (next - previous);
  }

  int badgeProgress(JourneyBadge badge) => switch (badge) {
    JourneyBadge.firstDay ||
    JourneyBadge.fiveDays ||
    JourneyBadge.fifteenDays => days,
    JourneyBadge.threeTargets => coreTargets,
    JourneyBadge.threeWeeks => longestWeeks,
    JourneyBadge.reflection => reflectionDays,
  };

  static int badgeGoal(JourneyBadge badge) => switch (badge) {
    JourneyBadge.firstDay => 1,
    JourneyBadge.fiveDays => 5,
    JourneyBadge.fifteenDays => 15,
    JourneyBadge.threeTargets || JourneyBadge.threeWeeks => 3,
    JourneyBadge.reflection => 5,
  };

  bool earned(JourneyBadge badge) => badgeProgress(badge) >= badgeGoal(badge);
  int get badgesEarned => JourneyBadge.values.where(earned).length;
}

JourneySummary computeJourney(
  Iterable<JourneyActivity> activities, {
  required DateTime now,
}) {
  final today = journeyDay(now);
  final thisWeek = _monday(today);
  final days = <DateTime>{};
  final reflections = <DateTime>{};
  final targets = <String>{};
  for (final a in activities) {
    if (a.finishedAt.isAfter(now)) continue;
    final day = journeyDay(a.finishedAt);
    days.add(day);
    if (a.reflected) reflections.add(day);
    targets.addAll(a.targets.intersection(journeyTargetFamilies));
  }
  final weeks = days.map(_monday).toSet().toList()..sort();
  var run = 0;
  var longest = 0;
  DateTime? last;
  for (final w in weeks) {
    run = last != null && w.difference(last).inDays == 7 ? run + 1 : 1;
    if (run > longest) longest = run;
    last = w;
  }
  // An ongoing week with no practice yet doesn't break an active series.
  final active = last != null && thisWeek.difference(last).inDays <= 7
      ? run
      : 0;
  final level = journeyThresholds.lastIndexWhere(
    (threshold) => days.length >= threshold,
  );
  return JourneySummary(
    days: days.length,
    level: level,
    weekDays: days.where((day) => !day.isBefore(thisWeek)).length,
    currentWeeks: active,
    longestWeeks: longest,
    todayPracticed: days.contains(today),
    todayReflected: reflections.contains(today),
    reflectionDays: reflections.length,
    targets: Set.unmodifiable(targets),
  );
}

/// A user-specific, private projection. Read the current owner's diary,
/// including unsynced local rows, rather than caching across account changes.
String? journeyOwner(AsyncValue<Session> session) => session.isLoading
    ? null
    : switch (session) {
        AsyncData(value: SignedInSession(:final userId)) => userId,
        _ => null,
      };

final class JourneySnapshot {
  const JourneySnapshot(this.ownerId, this.summary);
  final String ownerId;
  final JourneySummary summary;
}

final journeyProvider = FutureProvider.autoDispose<JourneySnapshot?>((
  ref,
) async {
  final owner = ref.watch(sessionProvider.select(journeyOwner));
  if (owner == null) return null;
  ref.watch(trainingTickProvider);
  final now = ref.watch(clockProvider)();
  final diary = await ref.watch(trainingDiaryProvider.future);
  if (diary == null || diary.ownerId != owner) return null;
  final sessions = await diary.sessions();
  return JourneySnapshot(
    owner,
    computeJourney([
      for (final s in sessions)
        if (journeyActivity(s.view) case final activity?) activity,
    ], now: now),
  );
});

/// Local user preference, not a club requirement. Zero disables the
/// challenge. The same diary gives the same progress on another device,
/// but the optional target is local until a synced setting is designed.
final journeyGoalProvider = NotifierProvider<JourneyGoal, int>(JourneyGoal.new);

class JourneyGoal extends Notifier<int> {
  static const _prefix = 'nysana.journey.weekDays.';
  String? _owner;

  @override
  int build() {
    _owner = ref.watch(sessionProvider.select(journeyOwner));
    final prefs = ref.watch(sharedPreferencesProvider);
    final owner = _owner;
    if (owner == null) return 0;
    final goal = prefs.getInt('$_prefix$owner');
    return goal != null && goal >= 0 && goal <= 3 ? goal : 2;
  }

  Future<bool> setDays(int days) async {
    final owner = _owner;
    if (owner == null || days < 0 || days > 3) return false;
    try {
      final ok = await ref
          .read(sharedPreferencesProvider)
          .setInt('$_prefix$owner', days);
      if (!ref.mounted || _owner != owner) return false;
      if (ok) state = days;
      return ok;
    } on Object {
      return false;
    }
  }
}
