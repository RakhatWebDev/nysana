import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nysana/shared/pilot.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Records calls; fails while [offline], refuses while [refuse].
class FakePilotTransport implements PilotTransport {
  var offline = false;
  var refuse = false;
  final events = <Map<String, Object?>>[];
  final errors = <Map<String, Object?>>[];
  final reports = <PilotReport>[];

  Future<void> _gate() async {
    if (offline) throw Exception('offline');
    if (refuse) throw const PilotRejected('pilot_invalid');
  }

  @override
  Future<void> track(PilotMeta meta, List<Map<String, Object?>> e) async {
    await _gate();
    events.addAll(e);
  }

  @override
  Future<void> crash(PilotMeta meta, List<Map<String, Object?>> e) async {
    await _gate();
    errors.addAll(e);
  }

  @override
  Future<void> report(PilotMeta meta, PilotReport r) async {
    await _gate();
    reports.add(r);
  }
}

Future<(PilotTelemetry, FakePilotTransport, SharedPreferences)> _make() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final transport = FakePilotTransport();
  final t = PilotTelemetry(
    prefs: prefs,
    transport: transport,
    meta: PilotMeta(
      installId: PilotTelemetry.installIdOf(prefs),
      version: '0.1.0+1',
      platform: 'android',
    ),
    clock: () => DateTime.utc(2026, 12, 17, 10),
  );
  return (t, transport, prefs);
}

void main() {
  test('the install id is made once and kept', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final a = PilotTelemetry.installIdOf(prefs);
    expect(a, hasLength(36));
    expect(PilotTelemetry.installIdOf(prefs), a);
  });

  test('screens: route templates, repeats skipped, Profile remembered '
      'as not-a-source', () async {
    final (t, transport, _) = await _make();
    t
      ..screenOpened('/training/s/:id')
      ..screenOpened('/training/s/:id')
      ..screenOpened('/me')
      ..screenOpened('/me/report');
    expect(t.screenBeforeProfile, '/training/s/:id');
    await t.flush();
    expect(transport.events.map((e) => e['name']), [
      '/training/s/:id',
      '/me',
      '/me/report',
    ]);
    expect(transport.events.first['kind'], 'screen');
    expect(transport.events.first['at'], '2026-12-17T10:00:00.000Z');
  });

  test('offline: everything waits, then leaves in one go', () async {
    final (t, transport, prefs) = await _make();
    transport.offline = true;
    t.event(PilotEvents.trainingStarted);
    t.error(StateError('секрет'), StackTrace.current);
    final sent = await t.report(text: '  Не сохраняется  ');
    expect(sent, isFalse);
    expect(t.pendingReports, 1);
    expect(
      prefs.getString(PilotTelemetry.eventsKey),
      contains('training_started'),
    );

    transport.offline = false;
    await t.flush();
    expect(t.pendingReports, 0);
    expect(transport.reports.single.text, 'Не сохраняется');
    expect(transport.events.single['name'], 'training_started');
    expect(transport.errors.single['type'], 'StateError');
    // The message never leaves the phone.
    expect(transport.errors.single.toString(), isNot(contains('секрет')));
  });

  test('a refused batch is dropped, not retried forever', () async {
    final (t, transport, _) = await _make();
    transport.refuse = true;
    t.event(PilotEvents.trainingFinished);
    await t.flush();
    transport.refuse = false;
    await t.flush();
    expect(transport.events, isEmpty);
  });

  test(
    'a report carries the screenshot and the screen before Profile',
    () async {
      final (t, transport, _) = await _make();
      t
        ..screenOpened('/tournaments/:slug')
        ..screenOpened('/me/report');
      final sent = await t.report(
        text: 'x',
        shot: Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0]),
      );
      expect(sent, isTrue);
      expect(transport.reports.single.screen, '/tournaments/:slug');
      expect(transport.reports.single.shot, '/9j/4A==');
    },
  );

  test('the same error in a loop: five records a run', () async {
    final (t, transport, _) = await _make();
    final st = StackTrace.current;
    for (var i = 0; i < 20; i++) {
      t.error(const FormatException('x'), st);
    }
    await t.flush();
    expect(transport.errors, hasLength(5));
  });

  test('disabled records nothing', () async {
    final t = PilotTelemetry.disabled();
    t
      ..screenOpened('/')
      ..event('x')
      ..error(Exception(), null);
    expect(await t.report(text: 'x'), isFalse);
    expect(t.pendingReports, 0);
  });
}
