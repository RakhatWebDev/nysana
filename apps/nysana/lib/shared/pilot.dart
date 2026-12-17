// Обратная связь для пилота (дизайн «Nysana: подготовка к пилоту», часть 1;
// migration 20261222001400_pilot_feedback.sql): the anonymous screen counter,
// crash records and «Сообщить о проблеме». Everything goes to our own
// Supabase, never to a third-party service.
//
// What leaves the phone:
// * events — a screen's route template (`/training/s/:id`, never an id) or a
//   named event (`training_finished`), the time, the app version and the
//   platform, under a random install id. No account, no Nysana number.
// * crashes — the error's type and the top of its stack, the screen, the
//   version. No message text: it can carry what a person typed.
// * a report — the text the person wrote, an optional screenshot, the
//   version, the phone model and the last screen before Profile. The server
//   links it to the signed-in account, if any.
//
// Each kind waits in its own queue in SharedPreferences and leaves when the
// server answers, so a phone without the internet sends it later.

import 'dart:async';
import 'dart:convert';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

/// The named events of the counter. The shared board adds its own two.
abstract final class PilotEvents {
  static const trainingStarted = 'training_started';
  static const trainingFinished = 'training_finished';
  static const boardStarted = 'board_started';
  static const boardFinished = 'board_finished';
}

/// Who sends: the install, the build and (for reports only) the phone.
@immutable
class PilotMeta {
  const PilotMeta({
    required this.installId,
    required this.version,
    required this.platform,
    this.device,
  });

  final String installId;

  /// `0.1.0+1`.
  final String version;

  /// `android`, `ios` or `web`.
  final String platform;

  /// `Google Pixel 7`, `Chrome`; null when unknown.
  final String? device;
}

/// One report waiting to leave.
@immutable
class PilotReport {
  const PilotReport({
    required this.id,
    required this.text,
    this.screen,
    this.shot,
  });

  factory PilotReport.fromJson(Map<String, Object?> json) => PilotReport(
    id: json['id']! as String,
    text: json['text']! as String,
    screen: json['screen'] as String?,
    shot: json['shot'] as String?,
  );

  /// Made on the phone, so a resend is not a second report.
  final String id;
  final String text;
  final String? screen;

  /// Base64 JPEG or PNG.
  final String? shot;

  Map<String, Object?> toJson() => {
    'id': id,
    'text': text,
    if (screen != null) 'screen': screen,
    if (shot != null) 'shot': shot,
  };
}

/// The server's refusal of a batch: it will never be accepted, so it is
/// dropped rather than retried forever.
class PilotRejected implements Exception {
  const PilotRejected(this.reason);

  final String reason;

  @override
  String toString() => 'PilotRejected($reason)';
}

/// The three calls. Throws [PilotRejected] for a refusal, anything else for
/// a failure worth retrying.
abstract interface class PilotTransport {
  Future<void> track(PilotMeta meta, List<Map<String, Object?>> events);

  Future<void> crash(PilotMeta meta, List<Map<String, Object?>> errors);

  Future<void> report(PilotMeta meta, PilotReport report);
}

/// [PilotTransport] over the `pilot_*` functions.
final class SupabasePilotTransport implements PilotTransport {
  SupabasePilotTransport(this._client);

  final SupabaseClient _client;

  Future<void> _call(String fn, Map<String, Object?> params) async {
    try {
      await _client.rpc<dynamic>(fn, params: params);
    } on PostgrestException catch (e) {
      // 22023 — invalid, P0001 — over the daily limit: neither gets better.
      if (e.code == '22023' || e.code == 'P0001') {
        throw PilotRejected(e.message);
      }
      rethrow;
    }
  }

  @override
  Future<void> track(PilotMeta meta, List<Map<String, Object?>> events) =>
      _call('pilot_track', {
        'p_install': meta.installId,
        'p_version': meta.version,
        'p_platform': meta.platform,
        'p_events': events,
      });

  @override
  Future<void> crash(PilotMeta meta, List<Map<String, Object?>> errors) =>
      _call('pilot_crash', {
        'p_install': meta.installId,
        'p_version': meta.version,
        'p_platform': meta.platform,
        'p_errors': errors,
      });

  @override
  Future<void> report(PilotMeta meta, PilotReport report) =>
      _call('pilot_report', {
        'p_id': report.id,
        'p_install': meta.installId,
        'p_text': report.text,
        'p_screen': report.screen,
        'p_version': meta.version,
        'p_platform': meta.platform,
        'p_device': meta.device,
        'p_shot': report.shot,
      });
}

/// The largest screenshot the server takes.
const pilotMaxShotBytes = 512 * 1024;

/// The counter, the crash records and the reports of one app run.
///
/// [PilotTelemetry.disabled] records nothing: tests and a build without
/// server settings.
class PilotTelemetry {
  PilotTelemetry({
    required SharedPreferences prefs,
    required PilotTransport transport,
    required this.meta,
    DateTime Function()? clock,
  }) : _prefs = prefs,
       _transport = transport,
       _clock = clock ?? DateTime.now,
       enabled = true;

  PilotTelemetry.disabled()
    : _prefs = null,
      _transport = null,
      _clock = DateTime.now,
      meta = const PilotMeta(installId: '', version: '', platform: ''),
      enabled = false;

  static const installKey = 'nysana.pilot.install';
  static const eventsKey = 'nysana.pilot.events';
  static const errorsKey = 'nysana.pilot.errors';
  static const reportsKey = 'nysana.pilot.reports';

  static const _maxEvents = 1000;
  static const _maxErrors = 50;
  static const _maxReports = 10;
  static const _batch = 200;

  final SharedPreferences? _prefs;
  final PilotTransport? _transport;
  final DateTime Function() _clock;
  final PilotMeta meta;
  final bool enabled;

  String? _screen;
  String? _beforeProfile;
  final Map<String, int> _seenErrors = {};
  Future<void>? _flushing;

  /// The install id, made once per install and kept on the device.
  static String installIdOf(SharedPreferences prefs) {
    final saved = prefs.getString(installKey);
    if (saved != null && saved.length == 36) return saved;
    final id = const Uuid().v4();
    unawaited(prefs.setString(installKey, id));
    return id;
  }

  /// Reads the build, the platform and the phone model.
  static Future<PilotMeta> readMeta(SharedPreferences prefs) async {
    final installId = installIdOf(prefs);
    var version = 'unknown';
    try {
      final info = await PackageInfo.fromPlatform();
      final v = info.buildNumber.isEmpty
          ? info.version
          : '${info.version}+${info.buildNumber}';
      if (RegExp(r'^[A-Za-z0-9.+_-]{1,40}$').hasMatch(v)) version = v;
    } catch (_) {}
    final platform = kIsWeb ? 'web' : defaultTargetPlatform.name.toLowerCase();
    String? device;
    try {
      final plugin = DeviceInfoPlugin();
      if (kIsWeb) {
        device = (await plugin.webBrowserInfo).browserName.name;
      } else if (defaultTargetPlatform == TargetPlatform.android) {
        final a = await plugin.androidInfo;
        device = '${a.manufacturer} ${a.model} · Android ${a.version.release}';
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        final i = await plugin.iosInfo;
        device = '${i.utsname.machine} · iOS ${i.systemVersion}';
      }
    } catch (_) {}
    if (device != null && device.length > 100) {
      device = device.substring(0, 100);
    }
    return PilotMeta(
      installId: installId,
      version: version,
      platform: platform,
      device: device,
    );
  }

  /// The screen on show now (a route template).
  String? get screen => _screen;

  /// The last screen outside Profile: where a person came from to report.
  String? get screenBeforeProfile => _beforeProfile;

  /// A screen was opened: [path] is its route template.
  void screenOpened(String path) {
    if (!enabled || path.isEmpty || path == _screen) return;
    _screen = path;
    if (!path.startsWith('/me')) _beforeProfile = path;
    _add(eventsKey, {'kind': 'screen', 'name': path, 'at': _now()}, _maxEvents);
  }

  /// A named event ([PilotEvents]).
  void event(String name) {
    if (!enabled) return;
    _add(eventsKey, {'kind': 'event', 'name': name, 'at': _now()}, _maxEvents);
    unawaited(flush());
  }

  /// An uncaught error: its type and the top of the stack, never its text.
  void error(Object error, StackTrace? stack) {
    if (!enabled) return;
    final type = error.runtimeType.toString();
    final frames = pilotStackTop(stack);
    final key = '$type\n${frames.split('\n').first}';
    // The same error in a loop: five records a run are enough.
    final seen = _seenErrors[key] = (_seenErrors[key] ?? 0) + 1;
    if (seen > 5) return;
    _add(errorsKey, {
      'type': type.length > 120 ? type.substring(0, 120) : type,
      'stack': frames,
      'screen': ?_screen,
      'at': _now(),
    }, _maxErrors);
    unawaited(flush());
  }

  /// Queues a report and tries to send it now. True when the server has it;
  /// false when it waits for the internet.
  Future<bool> report({required String text, Uint8List? shot}) async {
    if (!enabled) return false;
    final report = PilotReport(
      id: const Uuid().v4(),
      text: text.trim(),
      screen: _beforeProfile,
      shot: shot == null ? null : base64Encode(shot),
    );
    _add(reportsKey, report.toJson(), _maxReports);
    await flush();
    return !_read(reportsKey).any((r) => r['id'] == report.id);
  }

  /// Reports still waiting on this phone.
  int get pendingReports => enabled ? _read(reportsKey).length : 0;

  /// Sends whatever waits. One run at a time; a failure keeps the queue.
  Future<void> flush() {
    if (!enabled) return Future.value();
    return _flushing ??= _flush().whenComplete(() => _flushing = null);
  }

  Future<void> _flush() async {
    final transport = _transport!;
    // Reports first: a person is waiting for them.
    for (final r in _read(reportsKey)) {
      try {
        await transport.report(meta, PilotReport.fromJson(r));
      } on PilotRejected {
        // Dropped below with the sent ones.
      } catch (_) {
        return;
      }
      _remove(reportsKey, (x) => x['id'] == r['id']);
    }
    if (!await _sendBatches(errorsKey, transport.crash)) return;
    await _sendBatches(eventsKey, transport.track);
  }

  Future<bool> _sendBatches(
    String key,
    Future<void> Function(PilotMeta, List<Map<String, Object?>>) send,
  ) async {
    while (true) {
      final all = _read(key);
      if (all.isEmpty) return true;
      final batch = all.take(_batch).toList();
      try {
        await send(meta, batch);
      } on PilotRejected {
        // Dropped like a sent batch.
      } catch (_) {
        return false;
      }
      // Items added while sending stay.
      final rest = _read(key);
      unawaited(
        _prefs!.setString(
          key,
          jsonEncode(
            rest.length >= batch.length ? rest.sublist(batch.length) : [],
          ),
        ),
      );
    }
  }

  String _now() => _clock().toUtc().toIso8601String();

  List<Map<String, Object?>> _read(String key) {
    final raw = _prefs!.getString(key);
    if (raw == null) return [];
    try {
      return [
        for (final x in jsonDecode(raw) as List<dynamic>)
          (x as Map<String, dynamic>).cast<String, Object?>(),
      ];
    } catch (_) {
      return [];
    }
  }

  void _add(String key, Map<String, Object?> item, int max) {
    final all = _read(key)..add(item);
    final kept = all.length > max ? all.sublist(all.length - max) : all;
    unawaited(_prefs!.setString(key, jsonEncode(kept)));
  }

  void _remove(String key, bool Function(Map<String, Object?>) test) {
    final all = _read(key)..removeWhere(test);
    unawaited(_prefs!.setString(key, jsonEncode(all)));
  }
}

/// The first 12 frames of [stack], at most 4000 characters.
String pilotStackTop(StackTrace? stack) {
  if (stack == null) return '';
  final lines = stack
      .toString()
      .split('\n')
      .map((l) => l.trimRight())
      .where((l) => l.isNotEmpty)
      .take(12)
      .join('\n');
  return lines.length > 4000 ? lines.substring(0, 4000) : lines;
}

/// The app's [PilotTelemetry]. Records nothing until `main()` overrides it.
final pilotProvider = Provider<PilotTelemetry>(
  (ref) => PilotTelemetry.disabled(),
  name: 'pilotProvider',
);

/// Sends the screen on show to [telemetry] on every route change, and
/// whatever waits every minute and when the app goes to the background.
class PilotObserver extends StatefulWidget {
  const PilotObserver({
    super.key,
    required this.router,
    required this.telemetry,
    required this.child,
  });

  final GoRouter router;
  final PilotTelemetry telemetry;
  final Widget child;

  @override
  State<PilotObserver> createState() => _PilotObserverState();
}

class _PilotObserverState extends State<PilotObserver>
    with WidgetsBindingObserver {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (!widget.telemetry.enabled) return;
    WidgetsBinding.instance.addObserver(this);
    widget.router.routerDelegate.addListener(_onRoute);
    _onRoute();
    _timer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => unawaited(widget.telemetry.flush()),
    );
    unawaited(widget.telemetry.flush());
  }

  void _onRoute() {
    final path = widget.router.routerDelegate.currentConfiguration.fullPath;
    widget.telemetry.screenOpened(path);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.resumed) {
      unawaited(widget.telemetry.flush());
    }
  }

  @override
  void dispose() {
    if (widget.telemetry.enabled) {
      WidgetsBinding.instance.removeObserver(this);
      widget.router.routerDelegate.removeListener(_onRoute);
      _timer?.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
