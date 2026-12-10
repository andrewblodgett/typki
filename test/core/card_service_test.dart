import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:typki/core/anki/ankiconnect.dart';
import 'package:typki/core/anki/gateway.dart';
import 'package:typki/core/anki/note_type.dart' as note_type;
import 'package:typki/core/card_service.dart';
import 'package:typki/core/diagnose.dart';
import 'package:typki/core/domain/card.dart';

import '../support.dart';

const deck = 'Real Analysis';

CardDraft makeDraft({
  String front = '*Define* compactness.',
  String back = 'Every open cover has a finite subcover.',
}) => CardDraft(
  deckName: deck,
  templateName: 'definition',
  tags: ['real-analysis'],
  front: front,
  back: back,
);

/// A gateway whose field updates silently do nothing, as when the note is
/// open in Anki's editor.
class IgnoresFieldUpdates extends AnkiConnectGateway {
  IgnoresFieldUpdates(String url) : super(url: url);

  @override
  Future<void> updateNoteFields(int noteId, Map<String, String> fields) async {}
}

/// Serves [body] to every request, like a web server that is not AnkiConnect.
Future<HttpServer> serving(String body) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    request.response.write(body);
    await request.response.close();
  });
  return server;
}

void main() {
  late Directory temporary;
  late TestAnki anki;

  setUp(() async {
    temporary = Directory.systemTemp.createTempSync('typki-service-');
    anki = await TestAnki.start(temporary);
  });
  tearDown(() async {
    await anki.fakeAnki.close();
    temporary.deleteSync(recursive: true);
  });

  Future<int> addForeignNote(String front) async {
    await anki.gateway.createModel(
      'Basic',
      fieldNames: ['Front', 'Back'],
      css: '',
      templates: [
        {'Name': 'Card 1', 'Front': '{{Front}}', 'Back': '{{Back}}'},
      ],
    );
    return anki.anki.handle('addNote', {
          'note': {
            'deckName': 'Default',
            'modelName': 'Basic',
            'fields': {'Front': front, 'Back': 'a'},
          },
        })!
        as int;
  }

  test('the note type is created healthy', () async {
    expect((await anki.service.checkNoteType()).healthy, isTrue);
  });

  test('the note type is repaired', () async {
    final model = anki.anki.models[note_type.noteTypeName]!;
    model.fields.remove(note_type.rendererVersionField);
    model.css = 'broken';
    final health = await anki.service.checkNoteType();
    expect(health.missingFields, [note_type.rendererVersionField]);
    expect(health.stylingDiffers, isTrue);
    await anki.service.repairNoteType(health);
    expect((await anki.service.checkNoteType()).healthy, isTrue);
  });

  test('a new card stores its source and SVG', () async {
    final draft = makeDraft();
    final result = await anki.service.save(draft);
    expect(result.created, isTrue);
    final stored = anki.anki.notes[result.noteId]!;
    expect(stored.deckName, deck);
    expect(stored.tags, ['real-analysis']);
    expect(stored.fields[note_type.frontSourceField], draft.front);
    expect(stored.fields[note_type.sourceIdField], draft.sourceId);
    expect(stored.fields[note_type.frontField], startsWith('<svg'));
    expect(stored.fields[note_type.frontField], contains('compactness'));
  });

  test('saving again with the same source id updates instead of duplicating', () async {
    final draft = makeDraft();
    final first = await anki.service.save(draft);
    final second = await anki.service.save(draft);
    expect(second.created, isFalse);
    expect(second.noteId, first.noteId);
    expect(anki.anki.notes, hasLength(1));
  });

  test('two saves of one new card at once make one note', () async {
    final draft = makeDraft();
    await Future.wait([anki.service.save(draft), anki.service.save(draft)]);
    expect(anki.anki.notes, hasLength(1));
  });

  test('a compile error saves nothing', () async {
    await expectLater(
      anki.service.save(makeDraft(front: r'$ nope(x) $')),
      throwsA(
        isA<RenderFailedError>().having(
          (error) => error.cardRender.front.errors,
          'front errors',
          isNotEmpty,
        ),
      ),
    );
    expect(anki.anki.notes, isEmpty);
  });

  test('a duplicate front is rejected', () async {
    await anki.service.save(makeDraft());
    await expectLater(anki.service.save(makeDraft()), throwsA(isA<DuplicateNoteError>()));
  });

  test('an edit updates in place and keeps the review history', () async {
    final noteId = (await anki.service.save(makeDraft())).noteId;
    anki.anki.notes[noteId]!.reviewCount = 7;
    final opened = await anki.service.open(noteId);
    expect(anki.service.isStale(opened, anki.library.preamble()), isFalse);
    final edited = CardDraft(
      deckName: 'Real Analysis::Topology',
      templateName: 'definition',
      tags: ['real-analysis', 'topology'],
      front: opened.frontSource,
      back: 'Every open cover has a *finite* subcover.',
      sourceId: opened.sourceId,
      noteId: noteId,
    );
    final result = await anki.service.save(edited);
    expect((result.noteId, result.created), (noteId, false));
    final stored = anki.anki.notes[noteId]!;
    expect(stored.reviewCount, 7);
    expect(stored.fields[note_type.backSourceField], edited.back);
    expect(stored.deckName, 'Real Analysis::Topology');
    expect(stored.tags, ['real-analysis', 'topology']);
    expect(anki.anki.notes, hasLength(1));
  });

  test('an edit keeps the original source id', () async {
    final original = makeDraft();
    final noteId = (await anki.service.save(original)).noteId;
    await anki.service.save(
      CardDraft(
        deckName: deck,
        templateName: 'blank',
        tags: [],
        front: '*Define* compactness.',
        back: 'changed',
        noteId: noteId,
      ),
    );
    expect(anki.anki.notes[noteId]!.fields[note_type.sourceIdField], original.sourceId);
  });

  test('a header change makes a card stale', () async {
    final noteId = (await anki.service.save(makeDraft())).noteId;
    anki.library.writeHeader('${anki.library.readHeader()}#let changed = 1\n');
    expect(anki.service.isStale(await anki.service.open(noteId), anki.library.preamble()), isTrue);
  });

  test('delete removes the note', () async {
    final noteId = (await anki.service.save(makeDraft())).noteId;
    await anki.service.delete(noteId);
    expect(anki.anki.notes.containsKey(noteId), isFalse);
  });

  test('a card deleted in Anki is saved as a new note', () async {
    final draft = makeDraft();
    final deletedId = (await anki.service.save(draft)).noteId;
    anki.anki.notes.clear();
    final edited = CardDraft(
      deckName: deck,
      templateName: '',
      tags: [],
      front: 'edited front',
      back: 'edited back',
      sourceId: draft.sourceId,
      noteId: deletedId,
    );
    final result = await anki.service.save(edited);
    expect(result.created, isTrue);
    expect(result.noteId, isNot(deletedId));
    expect(anki.anki.notes[result.noteId]!.fields[note_type.frontSourceField], 'edited front');
  });

  test('a search with "or" never reaches other note types', () async {
    await addForeignNote('zeta');
    await anki.service.save(makeDraft(front: 'alpha'));
    await anki.service.save(makeDraft(front: 'beta'));
    final result = await anki.service.search('alpha or zeta');
    expect(result.cards.map((summary) => summary.card.frontSource), ['alpha']);
    expect((await anki.service.search('alpha or beta')).total, 2);
    expect((await anki.service.search('')).total, 2);
  });

  test("open refuses notes Typki didn't make", () async {
    final foreignId = await addForeignNote('q');
    await expectLater(anki.service.open(foreignId), throwsA(isA<NotTypkiNoteError>()));
  });

  test('an update Anki did not apply is noticed', () async {
    final draft = makeDraft();
    final noteId = (await anki.service.save(draft)).noteId;
    final stubborn = CardService(
      IgnoresFieldUpdates(anki.fakeAnki.url),
      anki.library,
      anki.service.renderer,
    );
    await expectLater(
      stubborn.save(
        CardDraft(
          deckName: deck,
          templateName: 'blank',
          tags: [],
          front: 'new front',
          back: 'new back',
          sourceId: draft.sourceId,
          noteId: noteId,
        ),
      ),
      throwsA(
        isA<AnkiError>().having((error) => error.message, 'message', contains('did not apply')),
      ),
    );
  });

  test('search lists the newest first, with staleness', () async {
    final first = (await anki.service.save(makeDraft(front: 'first card'))).noteId;
    final second = (await anki.service.save(makeDraft(front: 'second card'))).noteId;
    await anki.service.save(
      CardDraft(
        deckName: 'Biology',
        templateName: 'blank',
        tags: [],
        front: 'cell',
        back: 'unit of life',
      ),
    );
    final result = await anki.service.search('"deck:$deck"');
    expect(result.total, 2);
    expect(result.cards.map((summary) => summary.card.noteId), [second, first]);
    expect(result.cards.any((summary) => summary.stale), isFalse);
    anki.library.writeHeader('${anki.library.readHeader()}#let changed = 2\n');
    expect((await anki.service.search('')).cards.every((summary) => summary.stale), isTrue);
  });

  test('search by text finds the words in the description', () async {
    await anki.service.save(makeDraft(front: 'Bolzano Weierstrass'));
    await anki.service.save(makeDraft(front: 'Heine Borel'));
    final result = await anki.service.search('Borel');
    expect(result.cards.map((summary) => summary.card.frontSource), ['Heine Borel']);
  });

  test('other servers are not mistaken for AnkiConnect', () async {
    for (final body in ['<html>hello</html>', '{}']) {
      final server = await serving(body);
      final gateway = AnkiConnectGateway(url: 'http://127.0.0.1:${server.port}');
      await expectLater(gateway.version(), throwsA(isA<NotAnkiConnectError>()));
      await server.close(force: true);
    }
  });

  test('only refused connections are retried', () async {
    expect(
      wasNeverSent(const SocketException('refused', osError: OSError('refused', 111))),
      isTrue,
    );
    expect(wasNeverSent(const SocketException('reset', osError: OSError('reset', 104))), isFalse);
    expect(wasNeverSent(TimeoutException('slow')), isFalse);
    final closed = AnkiConnectGateway(url: 'http://127.0.0.1:9');
    await expectLater(closed.version(), throwsA(isA<AnkiUnavailableError>()));
  });

  test('the diagnostic report shows the header and how cards are stored', () async {
    final noteId = (await anki.service.save(makeDraft(front: 'plain card'))).noteId;
    anki.anki.notes[noteId]!.fields[note_type.frontField] =
        '<svg viewBox="0 0 595.276 841.89"><path fill="#ffffff"/></svg>';
    final report = await diagnosticReport(anki.library, anki.gateway, fetchedTypst);
    expect(report, contains(r'#let RRR = $bb(R)$'));
    expect(report, contains('stored in Anki: 595x842pt, white fill: True'));
    final recompiled = report.split('\n').firstWhere((line) => line.startsWith('  compiled now:'));
    expect(recompiled, contains('white fill: False'));
    expect(recompiled, contains('errors: []'));
    final unreachable = await diagnosticReport(
      anki.library,
      AnkiConnectGateway(url: 'http://127.0.0.1:9'),
      fetchedTypst,
    );
    expect(unreachable, contains('not reachable'));
    anki.library.headerFile.deleteSync();
    expect(
      await diagnosticReport(anki.library, anki.gateway, fetchedTypst),
      contains('header.typ is MISSING'),
    );
  });
}
