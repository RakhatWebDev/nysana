import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

void main() {
  test('Event round-trips through JSON with snake_case keys', () {
    final json = <String, Object?>{
      'event_id': '00000000-0000-7000-8000-000000000001',
      'type': 'score.entered',
      'stage_id': '00000000-0000-7000-8000-0000000000aa',
      'unit_id': '00000000-0000-7000-8000-0000000000bb',
      'author_person_id': '00000000-0000-7000-8000-0000000000cc',
      'on_behalf_of_person_id': null,
      'source': 'device',
      'supersedes_event_id': null,
      'authority_ref': null,
      'unit_event_no': 1,
      'stage_event_no': null,
      'stage_event_no_seen': 0,
      'seq': 42,
      'effective_at_ms': 1757570400000,
      'payload': {'x': 1},
    };
    final e = Event.fromJson(json);
    expect(e.isStageEvent, isFalse);
    expect(e.effectiveAuthor, '00000000-0000-7000-8000-0000000000cc');
    expect(e.seq, 42);
    expect(e.toJson(), json);
  });

  test('effectiveAuthor is the on-behalf-of person when present', () {
    final e = Event(
      eventId: 'e',
      type: 'score.entered',
      stageId: 's',
      authorPersonId: 'head',
      onBehalfOfPersonId: 'judge',
      source: 'paper',
      effectiveAtMs: 0,
      payload: const {},
    );
    expect(e.effectiveAuthor, 'judge');
  });
}
