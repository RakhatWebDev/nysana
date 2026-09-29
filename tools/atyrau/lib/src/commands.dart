import 'cli.dart';
import 'synth.dart';

/// The implemented commands, as the binary runs them.
final Map<String, CommandHandler> commandHandlers = {'synth': synthCommand};
