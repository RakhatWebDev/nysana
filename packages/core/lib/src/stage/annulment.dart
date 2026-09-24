import '../events/event.dart';
import 'flags.dart';

/// События класса этапа: их аннулирует score.voided от head_judge (§2.6).
const Set<String> stageClassEventTypes = {
  'bracket.override',
  'seed.swapped',
  'entry.status_changed',
  'tie.resolved',
  'match.legacy_result',
};

/// Аннулирование решений этапа, не зависящее от порядка (§2.6).
///
/// [annulled] — события класса этапа, на которые ссылается хоть один
/// score.voided этого этапа; свёртка их пропускает, как отсутствующие.
/// [inertVoids] — такие void и void от них (void-of-void — no-op): в книгу
/// значений они не идут и сиротами не считаются.
final class StageAnnulments {
  final Set<String> annulled;
  final Set<String> inertVoids;
  const StageAnnulments._(this.annulled, this.inertVoids);

  /// [ordered] — события одного этапа в порядке свёртки.
  factory StageAnnulments.of(List<Event> ordered) {
    final stageClass = {
      for (final e in ordered)
        if (stageClassEventTypes.contains(e.type)) e.eventId,
    };
    final annulled = <String>{};
    final inert = <String>{};
    for (final e in ordered) {
      if (e.type != 'score.voided') continue;
      final target = e.supersedesEventId;
      if (stageClass.contains(target)) {
        annulled.add(target!);
        inert.add(e.eventId);
      }
    }
    // Void of an annulling void (и далее по цепочке) — no-op.
    for (final e in ordered) {
      if (e.type == 'score.voided' && inert.contains(e.supersedesEventId)) {
        inert.add(e.eventId);
      }
    }
    return StageAnnulments._(annulled, inert);
  }

  bool skips(Event e) =>
      annulled.contains(e.eventId) || inertVoids.contains(e.eventId);
}

/// Флаги invalid_value по id события (§2.6): score.voided этого события
/// снимает флаг, а сам void сиротой не становится.
final class EventKeyedFlags {
  final Map<String, StageFlag> _byEvent = {};

  /// События, чей флаг уже снят: повторный void такой цели — no-op.
  final Set<String> _clearedTargets = {};

  /// void, снявшие флаг, и void от них (no-op).
  final Set<String> _clearing = {};

  void flag(String code, Event e) =>
      _byEvent[e.eventId] = StageFlag(code, e.eventId);

  /// true — void поглощён: снял флаг, повторил снятие или это void-of-void
  /// такого снятия.
  bool absorbVoid(Event v) {
    final target = v.supersedesEventId;
    if (target == null) return false;
    if (_byEvent.remove(target) != null) {
      _clearedTargets.add(target);
    } else if (!_clearedTargets.contains(target) &&
        !_clearing.contains(target)) {
      return false;
    }
    _clearing.add(v.eventId);
    return true;
  }

  Iterable<StageFlag> get flags => _byEvent.values;
}
