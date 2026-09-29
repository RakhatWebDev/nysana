import 'dart:io';

import 'package:atyrau/src/cli.dart';

Future<void> main(List<String> args) async {
  final code = await runCli(args, out: stdout, err: stderr);
  await stdout.flush();
  await stderr.flush();
  exit(code);
}
