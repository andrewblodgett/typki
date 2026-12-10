/// The `typki` command, for coding agents and scripts. It shares lib/core with
/// the app and never imports Flutter, so it builds with `dart compile exe` and
/// runs in a terminal without a display.
library;

import 'dart:io';

import 'package:typki/core/render/typst_cli.dart';
import 'package:typki/core/version.dart';

const usage = '''
Usage: typki --version

Typki is moving to Flutter, and this command is the start of its command
line. Adding cards from here comes in a later stage (docs/flutter-port.md).''';

Future<void> main(List<String> arguments) async {
  if (arguments case ['--version']) {
    final typst = locateTypst();
    final typstVersion = await TypstCli(typst).version();
    final typstStatus = typstVersion == null ? 'not found at $typst' : '$typstVersion at $typst';
    stdout.writeln('typki $typkiVersion (typst $typstStatus)');
    return;
  }
  stdout.writeln(usage);
  if (arguments case ['--help'] || ['-h']) return;
  exitCode = 64; // EX_USAGE
}
