import 'cli.dart';
import 'precheck.dart';
import 'synth.dart';

/// The implemented commands, as the binary runs them.
final Map<String, CommandHandler> commandHandlers = {
  'precheck': precheckCommand,
  'synth': synthCommand,
};
