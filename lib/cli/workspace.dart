/// What the commands work on: the library, Typst, Anki and the state folders,
/// each made only when a command first needs it.
library;

import 'dart:convert';
import 'dart:io';

import '../core/anki/ankiconnect.dart';
import '../core/anki/fake_anki.dart';
import '../core/card_service.dart';
import '../core/library/drafts.dart';
import '../core/library/store.dart';
import '../core/render/compiler.dart';
import '../core/render/typst_cli.dart';
import '../core/settings.dart';

const exitOk = 0;
const exitFailed = 1;
const exitUsage = 64; // EX_USAGE
const exitUnavailable = 69; // EX_UNAVAILABLE

/// Where a command reads and writes, so tests can run commands in-process.
final class Console {
  Console({
    required this.out,
    required this.err,
    required this.readInput,
    required this.environment,
    this.runningExecutable,
  });

  /// The real terminal.
  factory Console.standard() => Console(
    out: stdout,
    err: stderr,
    readInput: () => utf8.decoder.bind(stdin).join(),
    environment: Platform.environment,
  );

  final StringSink out;
  final StringSink err;

  /// All of standard input.
  final Future<String> Function() readInput;
  final Map<String, String> environment;

  /// Where to look for a typst binary beside this program; defaults to the
  /// running executable.
  final String? runningExecutable;
}

/// A command that cannot go on. The message is for the person or agent
/// running it.
class CommandFailure implements Exception {
  const CommandFailure(this.message, {this.exitCode = exitFailed});

  final String message;
  final int exitCode;

  @override
  String toString() => message;
}

final class Workspace {
  Workspace(this.console, {String? library, required this.ankiUrl, required this.useFakeAnki})
    : _requestedLibrary = library;

  final Console console;
  final String ankiUrl;
  final bool useFakeAnki;
  final String? _requestedLibrary;
  FakeAnkiConnect? _fakeAnki;
  CardService? _service;

  late final Library library = Library(
    resolveLibrary(requested: _requestedLibrary, environment: console.environment),
  );

  late final TypstCli typst = TypstCli(
    locateTypst(environment: console.environment, runningExecutable: console.runningExecutable),
  );

  DraftFolder get outbox => DraftFolder(_stateFolder(outboxDirectoryName));
  DraftFolder get review => DraftFolder(_stateFolder(reviewDirectoryName));

  Directory _stateFolder(String name) =>
      Directory('${stateDirectory(console.environment).path}/$name');

  /// The library, refusing one that has not been made yet: making it is the
  /// app's job, on its first run.
  Library existingLibrary() {
    if (!library.headerFile.existsSync()) {
      throw CommandFailure(
        'There is no Typki library at ${library.root.path} (no header.typ). '
        'Open the Typki app once to make one, or pass --library.',
      );
    }
    return library;
  }

  Future<AnkiConnectGateway> gateway({Duration timeout = const Duration(seconds: 10)}) async {
    if (!useFakeAnki) return AnkiConnectGateway(url: ankiUrl, timeout: timeout);
    final fake = _fakeAnki ??= await FakeAnkiConnect.start();
    return AnkiConnectGateway(url: fake.url, timeout: timeout);
  }

  Future<CardService> service() async {
    if (_service case final service?) return service;
    final library = existingLibrary();
    final Renderer renderer;
    try {
      renderer = await Renderer.start(
        typst,
        libraryRoot: library.root,
        fontDirectories: [library.fontsDirectory],
      );
    } on TypstMissingError catch (error) {
      throw CommandFailure(error.toString());
    }
    return _service = CardService(await gateway(), library, renderer);
  }

  Future<void> close() async => _fakeAnki?.close();
}
