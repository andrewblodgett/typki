/// The `typki` command, for coding agents and scripts. It shares lib/core with
/// the app and never imports Flutter, so it builds with `dart compile exe` and
/// runs in a terminal without a display. The commands are in lib/cli.
library;

import 'dart:io';

import 'package:typki/cli/typki_command.dart';
import 'package:typki/cli/workspace.dart';

Future<void> main(List<String> arguments) async {
  exitCode = await runTypki(arguments, Console.standard());
}
