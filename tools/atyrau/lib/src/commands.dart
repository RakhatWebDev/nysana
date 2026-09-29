import 'cli.dart';
import 'compare.dart';
import 'import/command.dart';
import 'precheck.dart';
import 'protocols.dart';
import 'recompute.dart';
import 'synth.dart';

/// The implemented commands, as the binary runs them.
final Map<String, CommandHandler> commandHandlers = {
  'precheck': precheckCommand,
  'import': importCommand,
  'recompute': recomputeCommand,
  'compare': compareCommand,
  'reconcile': reconcileCommand,
  'synth': synthCommand,
};
