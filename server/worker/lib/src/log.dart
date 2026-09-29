import 'dart:convert';

/// Уровень строки лога.
enum LogLevel { info, warn, error, alarm }

/// Структурные JSON-логи воркера (§1: сигналы тревоги в v1 — только они,
/// `/health` и `recompute_report`). Каждый вызов пишет ровно одну строку в
/// [_sink] (`stdout` в проде, буфер в тестах); поля со значением `null`
/// опускаются, а не пишутся как `null`.
final class Log {
  Log(this._sink, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final StringSink _sink;
  final DateTime Function() _clock;

  /// Эпоха текущей аренды блокировки (§4). Устанавливается воркером один
  /// раз при её получении и с этого момента сопровождает каждую строку —
  /// метод логирования эпоху не принимает, так как она не относится к
  /// одному вызову, а к процессу в целом.
  int? epoch;

  void info(
    String msg, {
    String? tournamentId,
    String? stageId,
    int? seq,
    Object? error,
    StackTrace? stack,
  }) => _write(LogLevel.info, msg, tournamentId, stageId, seq, error, stack);

  void warn(
    String msg, {
    String? tournamentId,
    String? stageId,
    int? seq,
    Object? error,
    StackTrace? stack,
  }) => _write(LogLevel.warn, msg, tournamentId, stageId, seq, error, stack);

  void error(
    String msg, {
    String? tournamentId,
    String? stageId,
    int? seq,
    Object? error,
    StackTrace? stack,
  }) => _write(LogLevel.error, msg, tournamentId, stageId, seq, error, stack);

  void alarm(
    String msg, {
    String? tournamentId,
    String? stageId,
    int? seq,
    Object? error,
    StackTrace? stack,
  }) => _write(LogLevel.alarm, msg, tournamentId, stageId, seq, error, stack);

  void _write(
    LogLevel level,
    String msg,
    String? tournamentId,
    String? stageId,
    int? seq,
    Object? error,
    StackTrace? stack,
  ) {
    final line = <String, Object?>{
      'ts': _clock().toIso8601String(),
      'level': level.name,
      'msg': msg,
      if (tournamentId != null) 'tournament_id': tournamentId,
      if (stageId != null) 'stage_id': stageId,
      if (seq != null) 'seq': seq,
      if (epoch != null) 'epoch': epoch,
      if (error != null) 'error': error.toString(),
      if (stack != null) 'stack': stack.toString(),
    };
    _sink.writeln(jsonEncode(line));
  }
}
