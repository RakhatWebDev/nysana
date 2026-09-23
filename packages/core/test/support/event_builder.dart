import 'package:nysana_core/nysana_core.dart';

Map<String, Object?> endSubject(String entry, int end) => {
  'subject': 'end',
  'entry_id': entry,
  'end': end,
};

Map<String, Object?> roundSubject(
  String match,
  int round,
  int side,
  String entry,
) => {
  'subject': 'round',
  'match_id': match,
  'round': round,
  'side': side,
  'entry_id': entry,
};

Map<String, Object?> shootoffSubject(
  String match,
  int side,
  String entry,
  int phase,
) => {
  'subject': 'shootoff',
  'match_id': match,
  'side': side,
  'entry_id': entry,
  'phase': phase,
};

Map<String, Object?> arrows(List<int?> a) => {'kind': 'arrows', 'arrows': a};
Map<String, Object?> total(int t) => {'kind': 'total', 'total': t};

/// Строит события с корректными счётчиками, как их выставил бы триггер
/// приёма: unit_event_no по единице, stage_event_no по этапу,
/// stage_event_no_seen — текущий счётчик этапа.
final class EventBuilder {
  EventBuilder({this.stageId = 'stage-1'});

  final String stageId;
  int _seq = 0;
  int _stageNo = 0;
  final Map<String, int> _unitNo = {};

  String _id() => 'ev-${(++_seq).toString().padLeft(5, '0')}';

  Event unit(
    String type,
    String unitId,
    Map<String, Object?> payload, {
    String author = 'judge-1',
    String? onBehalfOf,
    String? supersedes,
    String source = 'device',
  }) {
    final n = (_unitNo[unitId] ?? 0) + 1;
    _unitNo[unitId] = n;
    return Event(
      eventId: _id(),
      type: type,
      stageId: stageId,
      unitId: unitId,
      authorPersonId: author,
      onBehalfOfPersonId: onBehalfOf,
      source: source,
      supersedesEventId: supersedes,
      unitEventNo: n,
      stageEventNoSeen: _stageNo,
      effectiveAtMs: _seq * 1000,
      payload: payload,
    );
  }

  Event stage(
    String type,
    Map<String, Object?> payload, {
    String author = 'head-1',
    String? supersedes,
    String? authorityRef,
  }) {
    _stageNo++;
    final id = _id();
    return Event(
      eventId: id,
      type: type,
      stageId: stageId,
      authorPersonId: author,
      source: 'device',
      supersedesEventId: supersedes,
      authorityRef: authorityRef,
      stageEventNo: _stageNo,
      effectiveAtMs: _seq * 1000,
      payload: payload,
    );
  }

  // --- квалификация
  Event endArrows(
    String entry,
    int end,
    List<int?> a, {
    String author = 'judge-1',
  }) => unit('score.entered', 'u:end:$entry:$end', {
    'subject': endSubject(entry, end),
    'value': arrows(a),
  }, author: author);

  Event endTotal(String entry, int end, int t, {String author = 'judge-1'}) =>
      unit('score.entered', 'u:end:$entry:$end', {
        'subject': endSubject(entry, end),
        'value': total(t),
      }, author: author);

  Event endSubmit(String entry, int end, {String author = 'judge-1'}) => unit(
    'score.submitted',
    'u:end:$entry:$end',
    {'subject': endSubject(entry, end)},
    author: author,
  );

  /// Полный подход: ввод + submit.
  List<Event> end(
    String entry,
    int end,
    List<int?> a, {
    String author = 'judge-1',
  }) => [
    endArrows(entry, end, a, author: author),
    endSubmit(entry, end, author: author),
  ];

  // --- исправления
  Event correct(
    Event target,
    Map<String, Object?> value, {
    String author = 'head-1',
  }) => unit(
    'score.corrected',
    target.unitId!,
    {'value': value, 'reason_code': 'protest_upheld'},
    author: author,
    supersedes: target.eventId,
  );

  /// Аннулирование. Цель без единицы (событие этапа или void такого
  /// события) аннулирует head_judge событием уровня этапа с authority_ref.
  Event voidEvent(Event target, {String author = 'head-1'}) =>
      target.unitId == null
      ? stage(
          'score.voided',
          {'reason_code': 'jury_decision'},
          author: author,
          supersedes: target.eventId,
          authorityRef: 'decision-1',
        )
      : unit(
          'score.voided',
          target.unitId!,
          {'reason_code': 'entered_by_mistake'},
          author: author,
          supersedes: target.eventId,
        );

  // --- дуэль
  Event roundArrows(
    String match,
    int round,
    int side,
    String entry,
    List<int?> a, {
    String author = 'judge-1',
  }) => unit('score.entered', 'u:round:$match:$round:$side', {
    'subject': roundSubject(match, round, side, entry),
    'value': arrows(a),
  }, author: author);

  Event roundSubmit(
    String match,
    int round,
    int side,
    String entry, {
    String author = 'judge-1',
  }) => unit('score.submitted', 'u:round:$match:$round:$side', {
    'subject': roundSubject(match, round, side, entry),
  }, author: author);

  /// Раунд: ввод + submit для одной стороны.
  List<Event> round(
    String match,
    int round,
    int side,
    String entry,
    List<int?> a,
  ) => [
    roundArrows(match, round, side, entry, a),
    roundSubmit(match, round, side, entry),
  ];

  List<Event> shootoff(
    String match,
    int side,
    String entry,
    int phase,
    List<int?> a,
  ) => [
    unit('score.entered', 'u:so:$match:$side:$phase', {
      'subject': shootoffSubject(match, side, entry, phase),
      'value': arrows(a),
    }),
    unit('score.submitted', 'u:so:$match:$side:$phase', {
      'subject': shootoffSubject(match, side, entry, phase),
    }),
  ];

  Event matchCompleted(String match, {String author = 'judge-1'}) => unit(
    'match.completed',
    'u:match:$match',
    {'match_id': match},
    author: author,
  );

  Event measured(String match, int side, String entry, int mm) => unit(
    'shootoff.measured',
    'u:match:$match',
    {'match_id': match, 'side': side, 'entry_id': entry, 'distance_mm': mm},
  );

  Event judged(String match, int winnerSide) =>
      unit('shootoff.judged', 'u:match:$match', {
        'match_id': match,
        'winner_side': winnerSide,
        'reason_code': 'closest_to_center',
      }, author: 'head-1');

  // --- события этапа
  Event statusChanged(String entry, String status) => stage(
    'entry.status_changed',
    {'entry_id': entry, 'status': status, 'reason_code': 'test'},
  );

  Event tieResolved(List<Map<String, Object?>> groups) =>
      stage('tie.resolved', {'groups': groups});

  Event override(String match, int side, String? entry) =>
      stage('bracket.override', {
        'match_id': match,
        'side': side,
        'entry_id': entry,
        'reason_code': 'jury_decision',
      });

  Event seedSwap(int a, int b) => stage('seed.swapped', {
    'seed_a': a,
    'seed_b': b,
    'reason_code': 'jury_decision',
  });

  Event legacyResult(String match, String winner) => stage(
    'match.legacy_result',
    {'match_id': match, 'winner_entry_id': winner},
  );
}

Map<String, Object?> tieGroup(
  String key,
  List<String> members,
  List<String> order, {
  String method = 'shootoff',
}) => {
  'group_key': key,
  'members': members,
  'order': order,
  'method': method,
  'reason_code': 'test',
};
