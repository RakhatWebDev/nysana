import 'announce.dart';
import 'cli.dart';
import 'compare.dart';
import 'import/command.dart';
import 'precheck.dart';
import 'protocols.dart';
import 'recompute.dart';
import 'run.dart';
import 'synth.dart';

/// The implemented commands, as the binary runs them.
final Map<String, CommandHandler> commandHandlers = {
  'precheck': precheckCommand,
  'import': importCommand,
  'announce': announceCommand,
  'recompute': recomputeCommand,
  'compare': compareCommand,
  'run': runCommand,
  'reconcile': reconcileCommand,
  'synth': synthCommand,
};
