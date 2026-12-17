import 'dart:async';
import 'dart:io';

import 'package:nysana_worker/src/app.dart';
import 'package:nysana_worker/src/config.dart';
import 'package:nysana_worker/src/log.dart';
import 'package:nysana_worker/src/signals.dart';

/// Точка входа контейнера: конфигурация из окружения, `SIGTERM`/`SIGINT`
/// (на Windows — только `SIGINT`, см. [stopSignals]) —
/// штатная остановка (код 0), остальные коды — [ExitCode].
Future<void> main() async {
  final log = Log(stdout);
  final WorkerConfig config;
  try {
    config = WorkerConfig.fromEnv(Platform.environment);
  } on ConfigError catch (e) {
    log.error('bad configuration', error: e);
    exit(ExitCode.other);
  }
  final stop = Completer<void>();
  void onSignal(ProcessSignal _) {
    if (!stop.isCompleted) stop.complete();
  }

  final subs = [
    for (final signal in stopSignals(isWindows: Platform.isWindows))
      signal.watch().listen(onSignal),
  ];
  final code = await runWorker(config, log: log, stop: stop.future);
  for (final s in subs) {
    await s.cancel();
  }
  await stdout.flush();
  exit(code);
}
