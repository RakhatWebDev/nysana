import 'diary.dart';
import 'targets.dart';

/// Личные рекорды (пакет «Клубная жизнь», часть 2; спецификация
/// `docs/superpowers/specs/2026-12-17-records-design.md`): лучший
/// стандартный раунд на каждой мишени каталога из своего дневника. Чистая
/// функция — работает без сети.
///
/// Стандартный раунд — блок с подходами на мишени каталога, на её обычной
/// дистанции, с её числом стрел в подходе и ровно её числом подходов
/// (Жамбы 5×5 на 30 м, Қалқан 7×9 на 50 м …). Скрытые из статистики
/// тренировки не считаются.

/// Откуда результат: записал сам или записано в клубе (общая доска,
/// соревнование клуба). Официальный турнир — с сервера.
enum RecordTrust { self, club }

/// Лучший раунд одного уровня доверия.
final class PersonalBest {
  const PersonalBest({
    required this.targetKey,
    required this.trust,
    required this.points,
    required this.max,
    required this.at,
    required this.sessionId,
  });

  final String targetKey;
  final RecordTrust trust;
  final int points;

  /// Наибольшее за раунд (25, 63, 126, 315).
  final int max;

  /// Начало тренировки.
  final DateTime at;
  final String sessionId;
}

/// Личные рекорды мишени: лучший раунд «записал сам» и лучший «в клубе».
final class PersonalRecord {
  const PersonalRecord({required this.target, this.self, this.club});

  final TrainingTarget target;
  final PersonalBest? self;
  final PersonalBest? club;

  /// Лучший из двух (при равенстве — записанный в клубе).
  PersonalBest? get best => switch ((self, club)) {
    (final s?, final c?) => s.points > c.points ? s : c,
    (final s?, null) => s,
    (null, final c?) => c,
    _ => null,
  };
}

/// Наибольшее за стандартный раунд мишени.
int standardRoundMax(TrainingTarget t) => t.ends * t.arrowsPerEnd * t.maxZone;

/// Очки блока, если это стандартный раунд мишени [t]; иначе `null`.
int? standardRoundPoints(TrainingBlockInfo b, TrainingTarget t) {
  if (b.kind != BlockKind.ends) return null;
  if (b.disciplineKey != t.key) return null;
  if (b.distanceM != t.distanceM) return null;
  if (b.arrowsPerEnd != t.arrowsPerEnd) return null;
  if (b.ends.length != t.ends) return null;
  if (b.ends.any((e) => e.arrows != t.arrowsPerEnd)) return null;
  // Зоны: «попал или нет» — числом попаданий, мишень с зонами — очками.
  if ((b.scoring == Scoring.zones) == t.hitsOnly) return null;
  return b.points;
}

/// Личные рекорды по мишеням каталога, в порядке каталога; мишени без
/// стандартного раунда не показываются.
List<PersonalRecord> computePersonalRecords(
  Iterable<TrainingSessionView> sessions,
) {
  final best = <(String, RecordTrust), PersonalBest>{};
  for (final s in sessions) {
    if (s.session.statsHidden) continue;
    final trust = s.session.originCompId != null
        ? RecordTrust.club
        : RecordTrust.self;
    for (final b in s.blocks) {
      final t = targetOf(b.disciplineKey);
      if (t == null) continue;
      final points = standardRoundPoints(b, t);
      if (points == null) continue;
      final key = (t.key, trust);
      final old = best[key];
      // Равный результат не перебивает: рекорд — у первого.
      if (old != null &&
          (old.points > points ||
              (old.points == points &&
                  !s.session.startedAt.isBefore(old.at)))) {
        continue;
      }
      best[key] = PersonalBest(
        targetKey: t.key,
        trust: trust,
        points: points,
        max: standardRoundMax(t),
        at: s.session.startedAt,
        sessionId: s.session.id,
      );
    }
  }
  return [
    for (final t in trainingTargets)
      if (best[(t.key, RecordTrust.self)] != null ||
          best[(t.key, RecordTrust.club)] != null)
        PersonalRecord(
          target: t,
          self: best[(t.key, RecordTrust.self)],
          club: best[(t.key, RecordTrust.club)],
        ),
  ];
}
