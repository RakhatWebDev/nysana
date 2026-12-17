import 'dart:io';

/// Сигналы штатной остановки, на которые подписывается процесс воркера.
///
/// На Windows Dart умеет слушать только `SIGINT` (Ctrl-C) и `SIGHUP`:
/// `ProcessSignal.sigterm.watch()` там бросает `SignalException`, и воркер
/// падал при старте. В контейнере (Linux) — `SIGTERM` и `SIGINT`.
List<ProcessSignal> stopSignals({required bool isWindows}) => isWindows
    ? const [ProcessSignal.sigint]
    : const [ProcessSignal.sigterm, ProcessSignal.sigint];
