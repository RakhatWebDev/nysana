import 'dart:convert';

import 'package:nysana_worker/src/log.dart';
import 'package:test/test.dart';

void main() {
  late StringBuffer buffer;
  late Log log;

  setUp(() {
    buffer = StringBuffer();
    log = Log(buffer, clock: () => DateTime.utc(2026, 9, 25, 12, 0, 0));
  });

  Map<String, Object?> writtenLine() {
    final text = buffer.toString();
    expect(
      text.split('\n').where((l) => l.isNotEmpty),
      hasLength(1),
      reason: 'each call writes exactly one line',
    );
    return jsonDecode(text.trim()) as Map<String, Object?>;
  }

  test('info writes one valid JSON line with the base fields', () {
    log.info('hello');
    final line = writtenLine();

    expect(line['level'], 'info');
    expect(line['msg'], 'hello');
    expect(line['ts'], '2026-09-25T12:00:00.000Z');
  });

  test('alarm carries level=alarm', () {
    log.alarm('mismatch');
    expect(writtenLine()['level'], 'alarm');
  });

  test('warn and error carry their own level', () {
    log = Log(buffer, clock: () => DateTime.utc(2026, 9, 25));
    log.warn('w');
    expect(writtenLine()['level'], 'warn');

    buffer.clear();
    log.error('e');
    expect(writtenLine()['level'], 'error');
  });

  test('null fields are omitted, not written as null', () {
    log.info('hello');
    final line = writtenLine();

    expect(line.containsKey('tournament_id'), isFalse);
    expect(line.containsKey('stage_id'), isFalse);
    expect(line.containsKey('seq'), isFalse);
    expect(line.containsKey('epoch'), isFalse);
  });

  test('tournamentId, stageId and seq are included when given', () {
    log.info('hello', tournamentId: 't1', stageId: 's1', seq: 42);
    final line = writtenLine();

    expect(line['tournament_id'], 't1');
    expect(line['stage_id'], 's1');
    expect(line['seq'], 42);
  });

  test('epoch, once set on the logger, is included on every later line', () {
    log.info('before');
    expect(writtenLine().containsKey('epoch'), isFalse);

    buffer.clear();
    log.epoch = 7;
    log.info('after');
    expect(writtenLine()['epoch'], 7);
  });
}
