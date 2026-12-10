import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:typki/cli/typki_command.dart';
import 'package:typki/cli/workspace.dart';
import 'package:typki/core/anki/note_type.dart' as note_type;
import 'package:typki/core/library/drafts.dart';
import 'package:typki/core/settings.dart';

import '../support.dart';

/// Nothing listens here, so Anki looks closed.
const closedAnki = 'http://127.0.0.1:9';

/// One run of the command line, with what it printed.
final class Run {
  Run(this.exitCode, this.out, this.err);

  final int exitCode;
  final String out;
  final String err;

  Map<String, Object?> get json => jsonDecode(out) as Map<String, Object?>;

  List<Map<String, Object?>> get cards => [
    for (final card in json['cards']! as List<Object?>) card! as Map<String, Object?>,
  ];
}

void main() {
  late Directory temporary;
  late TestAnki anki;
  late Map<String, String> environment;

  setUp(() async {
    temporary = Directory.systemTemp.createTempSync('typki-cli-');
    anki = await TestAnki.start(temporary);
    environment = {
      'HOME': temporary.path,
      'XDG_DATA_HOME': '${temporary.path}/data',
      'TYPKI_TYPST': fetchedTypst.executable,
    };
  });
  tearDown(() async {
    await anki.fakeAnki.close();
    temporary.deleteSync(recursive: true);
  });

  /// Runs `typki` with [arguments], on the test library and the fake Anki
  /// unless the arguments name others.
  Future<Run> typki(List<String> arguments, {String input = '', bool onTestSetup = true}) async {
    final out = StringBuffer();
    final err = StringBuffer();
    final console = Console(
      out: out,
      err: err,
      readInput: () async => input,
      environment: environment,
    );
    final setup = onTestSetup
        ? ['--library', anki.library.root.path, '--anki-url', anki.fakeAnki.url]
        : <String>[];
    final exitCode = await runTypki([...setup, ...arguments], console);
    return Run(exitCode, out.toString(), err.toString());
  }

  DraftFolder stateFolder(String name) =>
      DraftFolder(Directory('${stateDirectory(environment).path}/$name'));

  group('add', () {
    test('a card given as flags is saved, with its template tag', () async {
      final run = await typki([
        'add',
        '--deck',
        'Calculus',
        '--tags',
        'derivatives',
        '--template',
        'Theorem',
        '--front',
        r'#Theorem[MVT][$f$ is differentiable]',
        '--back',
        r"$f(b) - f(a) = f'(c)(b - a)$",
      ]);
      expect(run.exitCode, exitOk, reason: run.err);
      expect(run.out, startsWith('card 1: saved to Anki as note'));
      final note = anki.anki.notes.values.single;
      expect(note.deckName, 'Calculus');
      expect(note.tags, ['derivatives', 'Theorem']);
      expect(note.fields[note_type.frontField], startsWith('<svg'));
    });

    test('a JSON batch is saved, and the result can be read as JSON', () async {
      final run = await typki(
        ['add', '--json', '--format', 'json'],
        input: jsonEncode([
          {'deck': 'Analysis', 'front': r'Uses $RRR$', 'back': 'a'},
          {
            'deck': 'Analysis',
            'front': 'second',
            'back': 'b',
            'tags': ['x'],
          },
        ]),
      );
      expect(run.exitCode, exitOk, reason: run.out);
      expect(run.json['ok'], isTrue);
      expect(run.cards.map((card) => card['status']), ['saved', 'saved']);
      expect(anki.anki.notes.keys, unorderedEquals(run.cards.map((card) => card['note_id'])));
    });

    test('one compile error keeps the whole batch out, and says where', () async {
      final run = await typki(
        ['add', '--json', '--format', 'json'],
        input: jsonEncode([
          {'deck': 'D', 'front': 'fine', 'back': 'fine'},
          {'deck': 'D', 'front': 'fine', 'back': 'line one\n\$x + nope\$'},
        ]),
      );
      expect(run.exitCode, exitFailed);
      expect(run.json['ok'], isFalse);
      expect(run.cards.map((card) => card['status']), ['held', 'rejected']);
      final problem = (run.cards[1]['problems']! as List<Object?>).single! as Map<String, Object?>;
      expect(problem, containsPair('side', 'back'));
      expect(problem, containsPair('line', 2));
      expect(problem, containsPair('column', 6));
      expect(problem['message'], contains('nope'));
      expect(anki.anki.notes, isEmpty);
    });

    test('the text output shows the error and its hints', () async {
      final run = await typki(['add', '--deck', 'D', '--front', r'$nope$', '--back', 'b']);
      expect(run.exitCode, exitFailed);
      expect(run.out, contains('card 1: rejected\n  front:1:2: unknown variable: nope'));
      expect(run.out, contains('    hint: '));
    });

    test('a missing deck, an unknown template and placeholders are rejected', () async {
      final run = await typki(
        ['add', '--json', '--format', 'json'],
        input: jsonEncode([
          {'front': 'no deck', 'back': 'b'},
          {'deck': 'D', 'front': 'x', 'back': 'b', 'template': 'Lemma'},
          {'deck': 'D', 'front': '#Theorem[«name»][x]', 'back': 'b'},
        ]),
      );
      String messageOf(int card) =>
          ((run.cards[card]['problems']! as List<Object?>).single! as Map)['message']! as String;
      expect(messageOf(0), contains('no deck'));
      expect(messageOf(1), contains('no template "Lemma"'));
      expect(messageOf(1), contains('Definition, Theorem'));
      expect(messageOf(2), contains('placeholders'));
    });

    test('--check needs no deck and never reaches Anki', () async {
      final run = await typki([
        '--anki-url',
        closedAnki,
        'add',
        '--check',
        '--front',
        r'$x^2$',
        '--back',
        'b',
      ]);
      expect(run.exitCode, exitOk, reason: run.out);
      expect(run.out, 'card 1: compiles\n');
      expect(stateFolder(outboxDirectoryName).count(), 0);
      expect(anki.anki.notes, isEmpty);
    });

    test('--draft leaves the card for review instead of saving it', () async {
      final run = await typki([
        'add',
        '--draft',
        '--format',
        'json',
        '--deck',
        'D',
        '--template',
        'Definition',
        '--front',
        '#Definition[group][a set with an operation]',
        '--back',
        'b',
      ]);
      expect(run.exitCode, exitOk);
      final drafted = stateFolder(reviewDirectoryName).drafts().single;
      expect(drafted.sourceId, run.cards.single['source_id']);
      expect((drafted.deckName, drafted.templateName), ('D', 'Definition'));
      expect(drafted.tags, ['Definition']);
      expect(anki.anki.notes, isEmpty);
    });

    test('when Anki is closed the cards are queued in the outbox', () async {
      final run = await typki(
        ['--anki-url', closedAnki, 'add', '--json'],
        input: jsonEncode([
          {'deck': 'D', 'front': 'one', 'back': 'b'},
          {'deck': 'D', 'front': 'two', 'back': 'b'},
        ]),
      );
      expect(run.exitCode, exitOk);
      expect(run.out, contains('card 2: queued'));
      expect(
        stateFolder(outboxDirectoryName).drafts().map((draft) => draft.front),
        unorderedEquals(['one', 'two']),
      );
    });

    test('a duplicate front is rejected', () async {
      final card = ['add', '--deck', 'D', '--front', 'same', '--back', 'b'];
      expect((await typki(card)).exitCode, exitOk);
      final again = await typki(card);
      expect(again.exitCode, exitFailed);
      expect(again.out, contains('already has a card with this front'));
    });

    test('a fresh Anki gets the note type before the first card', () async {
      final run = await typki([
        '--library',
        anki.library.root.path,
        'add',
        '--fake-anki',
        '--deck',
        'D',
        '--front',
        'a',
        '--back',
        'b',
      ], onTestSetup: false);
      expect(run.exitCode, exitOk, reason: run.err);
      expect(run.out, startsWith('card 1: saved'));
    });

    test('usage mistakes exit 64', () async {
      expect(
        (await typki(['add', '--draft', '--check', '--front', 'a', '--back', 'b'])).exitCode,
        exitUsage,
      );
      expect((await typki(['add', '--json', '--front', 'a'])).exitCode, exitUsage);
      expect((await typki(['add', '--front', 'a'])).exitCode, exitUsage);
      final badJson = await typki(['add', '--json', '--format', 'json'], input: '{');
      expect(badJson.exitCode, exitUsage);
      expect(badJson.json['error'], contains('not valid JSON'));
    });
  });

  test('a library that was never made is refused', () async {
    final run = await typki([
      'add',
      '--library',
      '${temporary.path}/nowhere',
      '--check',
      '--front',
      'a',
      '--back',
      'b',
    ]);
    expect(run.exitCode, exitFailed);
    expect(run.err, contains('Open the Typki app once'));
  });

  test('decks lists the decks, and says when Anki is closed', () async {
    await anki.gateway.createDeck('Analysis');
    final run = await typki(['decks']);
    expect(run.out.split('\n'), containsAll(['Default', 'Analysis']));
    final closed = await typki(['decks', '--anki-url', closedAnki, '--format', 'json']);
    expect(closed.exitCode, exitUnavailable);
    expect(closed.json['ok'], isFalse);
    expect(closed.json['error'], contains('not reachable'));
  });

  test('templates lists each with its call', () async {
    expect((await typki(['templates'])).out, contains('Theorem  #Theorem[«name»][«statement»]'));
    final json = (await typki(['templates', '--format', 'json'])).json;
    expect(
      json['templates'],
      anyElement(equals({'name': 'Definition', 'call': '#Definition[«term»][«body»]'})),
    );
  });

  group('agent-guide', () {
    test('it is built from the header and the decks', () async {
      await anki.gateway.createDeck('Topology');
      final guide = (await typki(['agent-guide'])).out;
      expect(guide, contains('Use `--draft` unless the user explicitly asked'));
      expect(guide, contains('    #Theorem[«name»][«statement»]'));
      expect(guide, contains(r'    #let RRR = $bb(R)$'));
      expect(guide, contains('    Topology'));
    });

    test('it still comes when Anki is closed', () async {
      final run = await typki(['agent-guide', '--anki-url', closedAnki]);
      expect(run.exitCode, exitOk);
      expect(run.out, contains('The decks could not be listed'));
    });

    test('its example compiles', () async {
      final guide = (await typki(['agent-guide'])).out;
      final example = RegExp(r"<<'CARDS'\n(.*?)\n    CARDS", dotAll: true).firstMatch(guide)!;
      final run = await typki(['add', '--check', '--json'], input: example.group(1)!);
      expect(run.exitCode, exitOk, reason: run.out);
    });
  });

  test('--help points agents to the guide, and no command is a usage error', () async {
    final help = await typki(['--help'], onTestSetup: false);
    expect(help.exitCode, exitOk);
    expect(help.out, contains('typki agent-guide'));
    expect((await typki([], onTestSetup: false)).exitCode, exitUsage);
  });

  group('with no command', () {
    late File app;
    late List<List<String>> opened;

    setUp(() {
      app = File('${temporary.path}/$appExecutableName')..writeAsStringSync('');
      opened = [];
    });

    Future<int> bareTypki(List<String> arguments, {String? appPath}) => runTypki(
      arguments,
      Console(
        out: StringBuffer(),
        err: StringBuffer(),
        readInput: () async => '',
        environment: environment,
      ),
      appPath: appPath ?? app.path,
      openApp: (executable, arguments) async => opened.add([executable, ...arguments]),
    );

    test('opens the app installed beside it, passing on its options', () async {
      expect(await bareTypki(['--library', '/tmp/cards', '--fake-anki']), exitOk);
      expect(opened, [
        [app.path, '--library', '/tmp/cards', '--fake-anki'],
      ]);
    });

    test('prints its usage when no app is installed', () async {
      final missing = '${temporary.path}/nothing/$appExecutableName';
      expect(await bareTypki([], appPath: missing), exitUsage);
      expect(opened, isEmpty);
    });

    test('--help prints the usage instead of opening the app', () async {
      expect(await bareTypki(['--help']), exitOk);
      expect(opened, isEmpty);
    });
  });
}
