/// The `typki` command, for coding agents and scripts. It shares lib/core with
/// the app and never imports Flutter, so it builds with `dart compile exe` and
/// runs in a terminal without a display.
library;

import 'dart:io';

import 'package:args/args.dart';
import 'package:typki/core/anki/ankiconnect.dart';
import 'package:typki/core/anki/fake_anki.dart';
import 'package:typki/core/diagnose.dart';
import 'package:typki/core/library/store.dart';
import 'package:typki/core/render/typst_cli.dart';
import 'package:typki/core/settings.dart';
import 'package:typki/core/version.dart';

const usageExitCode = 64; // EX_USAGE

ArgParser buildParser() => ArgParser()
  ..addFlag('help', abbr: 'h', negatable: false, help: 'show this help')
  ..addFlag('version', negatable: false, help: 'print the Typki and Typst versions')
  ..addFlag(
    'diagnose',
    negatable: false,
    help: 'print the header and how recent cards are stored in Anki',
  )
  ..addOption('library', help: 'library folder (default: the one the app uses)')
  ..addOption('anki-url', defaultsTo: defaultAnkiUrl, help: 'AnkiConnect URL')
  ..addFlag('fake-anki', negatable: false, help: 'use an in-memory Anki for trying Typki out');

String usage(ArgParser parser) => '''
Usage: typki [options]

Typki is moving to Flutter. Adding cards from here comes in the next stage
(docs/flutter-port.md).

${parser.usage}''';

Future<void> main(List<String> arguments) async {
  final parser = buildParser();
  final ArgResults options;
  try {
    options = parser.parse(arguments);
  } on FormatException catch (error) {
    stderr.writeln('typki: ${error.message}\n\n${usage(parser)}');
    exitCode = usageExitCode;
    return;
  }
  final typst = TypstCli(locateTypst());
  if (options.flag('version')) {
    final typstVersion = await typst.version();
    final typstStatus = typstVersion == null
        ? 'not found at ${typst.executable}'
        : '$typstVersion at ${typst.executable}';
    stdout.writeln('typki $typkiVersion (typst $typstStatus)');
  } else if (options.flag('diagnose')) {
    await diagnose(options, typst);
  } else {
    stdout.writeln(usage(parser));
    if (!options.flag('help')) exitCode = usageExitCode;
  }
}

Future<void> diagnose(ArgResults options, TypstCli typst) async {
  final library = Library(resolveLibrary(requested: options.option('library')));
  final fake = options.flag('fake-anki') ? await FakeAnkiConnect.start() : null;
  try {
    final gateway = AnkiConnectGateway(url: fake?.url ?? options.option('anki-url')!);
    stdout.writeln(await diagnosticReport(library, gateway, typst));
  } finally {
    await fake?.close();
  }
}
