import 'dart:io';

import 'package:atyrau/src/cli.dart';
import 'package:atyrau/src/commands.dart';

Future<void> main(List<String> args) async {
  final code = await runCli(
    args,
    out: stdout,
    err: stderr,
    handlers: commandHandlers,
  );
  await stdout.flush();
  await stderr.flush();
  exit(code);
}
