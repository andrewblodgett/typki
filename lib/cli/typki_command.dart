/// The `typki` command line: the commands, their options, and how results
/// are printed for people (text) and for programs (`--format json`).
library;

import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:args/command_runner.dart';

import '../core/anki/ankiconnect.dart';
import '../core/anki/gateway.dart';
import '../core/diagnose.dart';
import '../core/domain/template.dart';
import '../core/library/store.dart';
import '../core/version.dart';
import 'agent_guide.dart';
import 'card_adder.dart';
import 'card_request.dart';
import 'workspace.dart';

/// The app's executable, which the installer puts beside this command.
const appExecutableName = 'typki-app';

/// Starts the app at [executable] with [arguments], without waiting for it.
typedef AppOpener = Future<void> Function(String executable, List<String> arguments);

Future<void> openDetached(String executable, List<String> arguments) =>
    Process.start(executable, arguments, mode: ProcessStartMode.detached);

/// Where the installed app is: beside the running `typki`.
String installedAppPath() =>
    File(Platform.resolvedExecutable).parent.uri.resolve(appExecutableName).toFilePath();

/// Runs the command line on [arguments] and returns the exit code. With no
/// command, it opens the app if one is installed beside it.
Future<int> runTypki(
  List<String> arguments,
  Console console, {
  String? appPath,
  AppOpener openApp = openDetached,
}) async {
  final runner = TypkiRunner(console, appPath: appPath ?? installedAppPath(), openApp: openApp);
  try {
    return await runner.run(arguments) ?? exitOk;
  } on UsageException catch (error) {
    console.err.writeln('typki: ${error.message}\n\n${error.usage}');
    return exitUsage;
  }
}

void _addSharedOptions(ArgParser parser) => parser
  ..addOption('library', help: 'library folder (default: the one the app uses)')
  ..addOption('anki-url', defaultsTo: defaultAnkiUrl, help: 'AnkiConnect URL')
  ..addFlag('fake-anki', negatable: false, help: 'use an in-memory Anki for trying Typki out');

void _addFormatOption(ArgParser parser) => parser.addOption(
  'format',
  allowed: ['text', 'json'],
  defaultsTo: 'text',
  help: 'how to print the result',
);

class TypkiRunner extends CommandRunner<int> {
  TypkiRunner(this.console, {required this.appPath, required this.openApp})
    : super('typki', 'Write Anki flashcards in Typst.', usageLineLength: 80) {
    argParser
      ..addFlag('version', negatable: false, help: 'print the Typki and Typst versions')
      ..addFlag(
        'diagnose',
        negatable: false,
        help: 'print the header and how recent cards are stored in Anki',
      );
    _addSharedOptions(argParser);
    for (final command in [AddCommand(), DecksCommand(), TemplatesCommand(), AgentGuideCommand()]) {
      addCommand(command);
    }
  }

  final Console console;
  final String appPath;
  final AppOpener openApp;

  @override
  String get usageFooter =>
      '\nCoding agents: run `typki agent-guide` to learn how to make cards for this user.';

  @override
  void printUsage() => console.out.writeln(usage);

  @override
  Future<int?> runCommand(ArgResults topLevelResults) async {
    if (topLevelResults.command == null) {
      if (topLevelResults.flag('version')) return _printVersion();
      if (topLevelResults.flag('diagnose')) return _diagnose(topLevelResults);
      if (!topLevelResults.flag('help') && File(appPath).existsSync()) {
        return _openApp(topLevelResults);
      }
      printUsage();
      return topLevelResults.flag('help') ? exitOk : exitUsage;
    }
    return super.runCommand(topLevelResults);
  }

  /// Opens the app with the library and Anki options given here.
  Future<int> _openApp(ArgResults options) async {
    await openApp(appPath, [
      for (final name in ['library', 'anki-url'])
        if (options.wasParsed(name)) ...['--$name', options.option(name)!],
      if (options.flag('fake-anki')) '--fake-anki',
    ]);
    return exitOk;
  }

  Future<int> _printVersion() async {
    final typst = Workspace(console, ankiUrl: defaultAnkiUrl, useFakeAnki: false).typst;
    final typstVersion = await typst.version();
    final typstStatus = typstVersion == null
        ? 'not found at ${typst.executable}'
        : '$typstVersion at ${typst.executable}';
    console.out.writeln('typki $typkiVersion (typst $typstStatus)');
    return exitOk;
  }

  Future<int> _diagnose(ArgResults options) async {
    final workspace = Workspace(
      console,
      library: options.option('library'),
      ankiUrl: options.option('anki-url')!,
      useFakeAnki: options.flag('fake-anki'),
    );
    try {
      final report = await diagnosticReport(
        workspace.library,
        await workspace.gateway(),
        workspace.typst,
      );
      console.out.writeln(report);
      return exitOk;
    } finally {
      await workspace.close();
    }
  }
}

/// What every Typki command shares: the library and Anki options, which may
/// come before or after the command's name, and failures printed in the
/// format asked for.
abstract class TypkiCommand extends Command<int> {
  TypkiCommand() {
    _addSharedOptions(argParser);
    if (offersJson) _addFormatOption(argParser);
  }

  Console get console => (runner! as TypkiRunner).console;

  /// Whether the command takes `--format json`.
  bool get offersJson => true;

  bool get jsonOutput => offersJson && argResults!.option('format') == 'json';

  /// The work of the command, returning its exit code.
  Future<int> execute(Workspace workspace);

  @override
  void printUsage() => console.out.writeln(usage);

  @override
  Future<int> run() async {
    final workspace = Workspace(
      console,
      library: _option('library'),
      ankiUrl: _option('anki-url')!,
      useFakeAnki: argResults!.flag('fake-anki') || globalResults!.flag('fake-anki'),
    );
    try {
      return await execute(workspace);
    } on CommandFailure catch (failure) {
      return _fail(failure.message, failure.exitCode);
    } on HeaderMissingError catch (error) {
      return _fail(error.message, exitFailed);
    } on AnkiUnavailableError catch (error) {
      return _fail(error.message, exitUnavailable);
    } on AnkiError catch (error) {
      return _fail(error.message, exitFailed);
    } finally {
      await workspace.close();
    }
  }

  /// The command's own value, else the one given before the command's name.
  String? _option(String name) =>
      argResults!.wasParsed(name) ? argResults!.option(name) : globalResults!.option(name);

  int _fail(String message, int exitCode) {
    if (jsonOutput) {
      printJson({'ok': false, 'error': message});
    } else {
      console.err.writeln('typki $name: $message');
    }
    return exitCode;
  }

  void printJson(Object? value) =>
      console.out.writeln(const JsonEncoder.withIndent('  ').convert(value));
}

class AddCommand extends TypkiCommand {
  AddCommand() {
    argParser
      ..addFlag(
        'json',
        negatable: false,
        help: 'read one card or a list of cards as JSON from stdin',
      )
      ..addFlag('draft', negatable: false, help: 'leave the cards for review in the app')
      ..addFlag('check', negatable: false, help: 'only compile, and report errors')
      ..addOption('front', help: 'the front, in Typst')
      ..addOption('back', help: 'the back, in Typst')
      ..addOption('deck', help: 'the deck, like "Real Analysis" or "Math::Topology"')
      ..addOption('tags', help: 'tags, separated by spaces')
      ..addOption('template', help: "the header's template the front calls, like Theorem");
  }

  @override
  String get name => 'add';

  @override
  String get description =>
      'Render cards with your header and save them to Anki. When Anki is closed '
      'they wait in the outbox until the app connects.';

  static const _cardFlags = ['front', 'back', 'deck', 'tags', 'template'];

  @override
  Future<int> execute(Workspace workspace) async {
    final options = argResults!;
    if (options.flag('draft') && options.flag('check')) {
      usageException('Use --draft or --check, not both.');
    }
    final mode = options.flag('check')
        ? AddMode.check
        : (options.flag('draft') ? AddMode.draft : AddMode.save);
    final requests = await _requests(options);
    final service = await workspace.service();
    final adder = CardAdder(service: service, outbox: workspace.outbox, review: workspace.review);
    final outcomes = await adder.add(requests, mode);
    if (jsonOutput) {
      printJson({
        'ok': outcomes.every((outcome) => outcome.ok),
        'cards': [for (final outcome in outcomes) _outcomeJson(outcome)],
      });
    } else {
      for (final (index, outcome) in outcomes.indexed) {
        console.out.writeln('card ${index + 1}: ${_describe(outcome)}');
      }
    }
    return outcomes.every((outcome) => outcome.ok) ? exitOk : exitFailed;
  }

  Future<List<CardRequest>> _requests(ArgResults options) async {
    if (options.flag('json')) {
      final given = _cardFlags.where(options.wasParsed);
      if (given.isNotEmpty) {
        usageException('--json reads the card from stdin; drop --${given.join(', --')}.');
      }
      try {
        return parseCardRequests(await console.readInput());
      } on FormatException catch (error) {
        throw CommandFailure(error.message, exitCode: exitUsage);
      }
    }
    final front = options.option('front');
    final back = options.option('back');
    if (front == null || back == null) {
      usageException('Give the card with --front and --back, or as JSON with --json.');
    }
    return [
      CardRequest(
        front: front,
        back: back,
        deck: options.option('deck'),
        tags: options.option('tags')?.split(RegExp(r'\s+')) ?? const [],
        template: options.option('template'),
      ),
    ];
  }

  String _describe(CardOutcome outcome) => switch (outcome) {
    Saved(:final noteId, created: true) => 'saved to Anki as note $noteId',
    Saved(:final noteId, created: false) => 'saved over its earlier version, note $noteId',
    Queued() => 'queued; Anki is closed, so the Typki app sends it when it connects',
    Drafted() => 'drafted; it waits for review in the Typki app',
    Checked() => 'compiles',
    Rejected(:final problems) => [
      'rejected',
      for (final problem in problems) ...[
        '  ${problem.describe()}',
        for (final hint in problem.hints) '    hint: $hint',
      ],
    ].join('\n'),
    Held() => 'not kept, because another card in this batch was rejected',
  };

  Map<String, Object?> _outcomeJson(CardOutcome outcome) => switch (outcome) {
    Saved(:final noteId, :final created) => {
      'status': 'saved',
      'note_id': noteId,
      'created': created,
    },
    Queued(:final sourceId) => {'status': 'queued', 'source_id': sourceId},
    Drafted(:final sourceId) => {'status': 'drafted', 'source_id': sourceId},
    Checked() => {'status': 'checked'},
    Rejected(:final problems) => {
      'status': 'rejected',
      'problems': [for (final problem in problems) problem.toJson()],
    },
    Held() => {'status': 'held'},
  };
}

class DecksCommand extends TypkiCommand {
  @override
  String get name => 'decks';

  @override
  String get description => 'List your Anki decks.';

  @override
  Future<int> execute(Workspace workspace) async {
    final decks = await (await workspace.gateway()).deckNames();
    if (jsonOutput) {
      printJson({'ok': true, 'decks': decks});
    } else {
      decks.forEach(console.out.writeln);
    }
    return exitOk;
  }
}

class TemplatesCommand extends TypkiCommand {
  @override
  String get name => 'templates';

  @override
  String get description => "List your header's templates, each with how to call it.";

  @override
  Future<int> execute(Workspace workspace) async {
    final header = workspace.existingLibrary().readHeader();
    final templates = templatesFromHeader(header).where((template) => template.name.isNotEmpty);
    if (jsonOutput) {
      printJson({
        'ok': true,
        'templates': [
          for (final template in templates) {'name': template.name, 'call': template.front},
        ],
      });
    } else {
      for (final template in templates) {
        console.out.writeln('${template.name}  ${template.front}');
      }
    }
    return exitOk;
  }
}

class AgentGuideCommand extends TypkiCommand {
  @override
  String get name => 'agent-guide';

  @override
  String get description => 'Print the instructions for coding agents making cards.';

  /// The guide should come quickly even when Anki is slow to answer.
  static const decksTimeout = Duration(seconds: 3);

  @override
  bool get offersJson => false;

  @override
  Future<int> execute(Workspace workspace) async {
    final header = workspace.existingLibrary().readHeader();
    List<String>? decks;
    String? decksProblem;
    try {
      decks = await (await workspace.gateway(timeout: decksTimeout)).deckNames();
    } on AnkiError catch (error) {
      decksProblem = error.message;
    }
    console.out.write(
      agentGuide(
        templates: templatesFromHeader(header),
        definitions: headerDefinitions(header),
        decks: decks,
        decksProblem: decksProblem,
      ),
    );
    return exitOk;
  }
}
