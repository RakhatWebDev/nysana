import 'diary.dart';

/// Кто соперник в матче: живой человек на соседнем месте или виртуальный.
enum OpponentKind {
  person,
  virtual;

  static OpponentKind? fromWire(Object? s) => switch (s) {
    'person' => person,
    'virtual' => virtual,
    _ => null,
  };
}

/// Ситуация виртуального соперника.
enum MatchScenario {
  /// «Догоняю»: старт с минусом (−3, по выбору −2).
  catchUp('catch_up'),

  /// «Соперник давит»: стреляет стабильно выше обычного уровня стрелка.
  pressure('pressure'),

  /// «Удержи»: старт с плюсом (+2), соперник чуть сильнее.
  hold('hold'),

  /// «Ровный»: соперник на уровне стрелка.
  even('even');

  const MatchScenario(this.wire);

  final String wire;

  static MatchScenario? fromWire(Object? s) {
    for (final m in values) {
      if (m.wire == s) return m;
    }
    return null;
  }
}

/// Сторона матча.
enum MatchSide {
  me,
  opponent;

  static MatchSide? fromWire(Object? s) => switch (s) {
    'me' => me,
    'opponent' => opponent,
    _ => null,
  };
}

/// Ответ разбора «помог ли ритуал».
enum RoutineHelped {
  yes,
  no,
  skipped;

  static RoutineHelped? fromWire(Object? s) {
    for (final r in values) {
      if (r.name == s) return r;
    }
    return null;
  }
}

/// Теги разбора «Где поплыл?», порядок — как на экране (миграция
/// 20261215000100: отставал, соперник давил, вёл и расслабился,
/// таргет-паника, всё ровно).
const matchReflectionTags = [
  'trailing',
  'pressure',
  'led_relaxed',
  'target_panic',
  'steady',
];

/// Предел заметки разбора матча.
const maxReflectionNoteLength = 500;

/// Подходов в матче по умолчанию (как в сетке турнира).
const defaultMatchEnds = 3;

/// Пределы схемы для матча (миграция 20261215000100).
const maxOpponentNameLength = 100;
const maxStartDiff = 20;

/// Настройка нового матча (лист «Новый матч»).
final class MatchSetup {
  const MatchSetup({
    required this.block,
    required this.opponent,
    this.opponentName,
    this.opponentPersonId,
    this.scenario,
    this.level,
    this.startDiff = 0,
  });

  /// Мишень, дистанция, стрел в подходе и подходов (`plannedEnds` `null` —
  /// [defaultMatchEnds]). Вид блока не важен: матч всегда `match`.
  final BlockSetup block;
  final OpponentKind opponent;

  /// Имя живого соперника (или Nysana ID в [opponentPersonId]).
  final String? opponentName;
  final String? opponentPersonId;

  /// Ситуация и уровень (0..1) — только у виртуального.
  final MatchScenario? scenario;
  final double? level;

  /// Стартовая разница очков (−3 «догоняю», +2 «удержи»).
  final int startDiff;
}

/// Счёт матча.
final class MatchScore {
  const MatchScore({
    required this.me,
    required this.opponent,
    required this.diff,
    required this.endsShot,
    required this.endsPlanned,
    required this.winner,
    required this.needsShootoff,
    required this.finished,
  });

  /// Свои очки (попадания) и очки соперника за отстрелянные подходы.
  final int me;
  final int opponent;

  /// `me − opponent + startDiff`: больше 0 — веду, меньше — отстаю.
  final int diff;
  final int endsShot;
  final int endsPlanned;

  /// Победитель доигранного матча; иначе `null`.
  final MatchSide? winner;

  /// Все подходы отстреляны, ничья, а кто ближе к центру — не отмечено.
  final bool needsShootoff;

  /// Отстреляны все подходы и есть победитель.
  final bool finished;
}

/// Счёт матча [b] по его подходам.
MatchScore matchScore(TrainingBlockInfo b) {
  var me = 0;
  var opponent = 0;
  for (final e in b.ends) {
    me += e.points;
    opponent += e.opponentPoints;
  }
  final diff = me - opponent + b.startDiff;
  final planned = b.plannedEnds ?? defaultMatchEnds;
  final all = b.ends.length >= planned;
  final shootoff = b.shootoffWinner;
  final MatchSide? winner;
  if (!all) {
    winner = null;
  } else if (diff != 0) {
    winner = diff > 0 ? MatchSide.me : MatchSide.opponent;
  } else {
    winner = shootoff;
  }
  return MatchScore(
    me: me,
    opponent: opponent,
    diff: diff,
    endsShot: b.ends.length,
    endsPlanned: planned,
    winner: winner,
    needsShootoff: all && diff == 0 && shootoff == null,
    finished: winner != null,
  );
}
