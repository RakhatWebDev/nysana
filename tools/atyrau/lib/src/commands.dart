import 'cli.dart';
import 'precheck.dart';
import 'protocols.dart';
import 'synth.dart';

/// The implemented commands, as the binary runs them.
final Map<String, CommandHandler> commandHandlers = {
  'precheck': precheckCommand,
  'reconcile': reconcileCommand,
  'synth': synthCommand,
};
