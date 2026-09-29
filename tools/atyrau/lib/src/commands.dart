import 'cli.dart';
import 'import/command.dart';
import 'precheck.dart';
import 'protocols.dart';
import 'synth.dart';

/// The implemented commands, as the binary runs them.
final Map<String, CommandHandler> commandHandlers = {
  'precheck': precheckCommand,
  'import': importCommand,
  'reconcile': reconcileCommand,
  'synth': synthCommand,
};
