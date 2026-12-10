import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:typki/core/anki/search.dart';
import 'package:typki/core/card_service.dart';
import 'package:typki/core/domain/card.dart';
import 'package:typki/core/library/store.dart';
import 'package:typki/core/rerender.dart';

import '../support.dart';

const deck = 'Real Analysis';

CardDraft blankCard(String front, String back, {String deckName = deck}) =>
    CardDraft(deckName: deckName, templateName: 'blank', tags: [], front: front, back: back);

Future<List<int>> addCards(CardService service, int count, {String deckName = deck}) async => [
  for (var index = 0; index < count; index++)
    (await service.save(
      blankCard('#defn[$deckName $index][meaning $index]', 'back $index', deckName: deckName),
    )).noteId,
];

void main() {
  late Directory temporary;
  late TestAnki anki;

  setUp(() async {
    temporary = Directory.systemTemp.createTempSync('typki-rerender-');
    anki = await TestAnki.start(temporary);
  });
  tearDown(() async {
    await anki.fakeAnki.close();
    temporary.deleteSync(recursive: true);
  });

  Map<int, Map<String, String>> fieldsSnapshot() => {
    for (final MapEntry(:key, :value) in anki.anki.notes.entries) key: Map.of(value.fields),
  };

  test('search escaping', () {
    expect(escapeSearchText(r'a_b*c"d\e'), r'a\_b\*c\"d\\e');
  });

  test('a header change marks every deck stale, and re-rendering updates them all', () async {
    final noteIds = [
      ...await addCards(anki.service, 40),
      ...await addCards(anki.service, 10, deckName: 'Biology'),
    ];
    final rerenderer = Rerenderer(anki.service);
    expect((await rerenderer.staleness()).staleCount, 0);
    anki.anki.notes[noteIds.first]!.reviewCount = 3;

    replaceDefn(anki.library, '#let defn(term, body) = [_#term:_ #body]');
    final staleness = await rerenderer.staleness();
    expect((staleness.staleCount, staleness.total), (50, 50));

    final dryRun = await rerenderer.run(staleness.staleNoteIds, apply: false);
    expect(dryRun.compiled, hasLength(50));
    expect(dryRun.failures, isEmpty);
    expect(dryRun.updated, isEmpty);
    expect((await rerenderer.staleness()).staleCount, 50);

    final progress = <RerenderProgress>[];
    final applied = await rerenderer.run(
      staleness.staleNoteIds,
      apply: true,
      onProgress: progress.add,
    );
    expect(applied.updated, hasLength(50));
    expect(progress.last, const RerenderProgress(done: 50, total: 50));
    expect((await rerenderer.staleness()).staleCount, 0);
    expect(anki.anki.notes[noteIds.first]!.reviewCount, 3);
    expect(anki.anki.notes, hasLength(50));
  });

  test('a broken header is blamed, and nothing is overwritten', () async {
    await addCards(anki.service, 50);
    final before = fieldsSnapshot();
    replaceDefn(anki.library, '#let defn(term, body) = [#undefined-function(term)]');
    final rerenderer = Rerenderer(anki.service);
    final staleness = await rerenderer.staleness();
    final dryRun = await rerenderer.run(staleness.staleNoteIds, apply: false);
    expect(dryRun.failures, hasLength(50));
    expect(
      dryRun.failures.every(
        (failure) => failure.diagnostics.any((diagnostic) => diagnostic.file == 'header.typ'),
      ),
      isTrue,
    );
    final applied = await rerenderer.run(staleness.staleNoteIds, apply: true);
    expect(applied.updated, isEmpty);
    expect(fieldsSnapshot(), before);
  });

  test('a partial failure updates only the cards that compile', () async {
    anki.library.writeHeader('${anki.library.readHeader()}#let special = [ok]\n');
    final good = await addCards(anki.service, 3);
    final bad = (await anki.service.save(blankCard('#defn[Special][x]', 'uses #special'))).noteId;
    final lines = anki.library.readHeader().split('\n').where((line) => !line.contains('special'));
    anki.library.writeHeader('${lines.join('\n')}\n');
    final rerenderer = Rerenderer(anki.service);
    final report = await rerenderer.run((await rerenderer.staleness()).staleNoteIds, apply: true);
    expect(report.updated..sort(), good..sort());
    expect(report.failures.map((failure) => failure.noteId), [bad]);
    expect((await rerenderer.staleness()).staleNoteIds, [bad]);
  });

  test('cancelling stops between chunks', () async {
    await addCards(anki.service, 60);
    replaceDefn(anki.library, '#let defn(term, body) = [#term -- #body]');
    final rerenderer = Rerenderer(anki.service);
    var cancelled = false;
    final report = await rerenderer.run(
      (await rerenderer.staleness()).staleNoteIds,
      apply: true,
      onProgress: (_) => cancelled = true,
      isCancelled: () => cancelled,
    );
    expect(report.cancelled, isTrue);
    expect(report.updated, hasLength(chunkSize));
    expect((await rerenderer.staleness()).staleCount, 60 - chunkSize);
  });

  test('re-rendered fields match a fresh save', () async {
    final noteId = (await addCards(anki.service, 1)).single;
    replaceDefn(anki.library, '#let defn(term, body) = [#term: #body]');
    final rerenderer = Rerenderer(anki.service);
    await rerenderer.run((await rerenderer.staleness()).staleNoteIds, apply: true);
    final opened = await anki.service.open(noteId);
    final fresh = await anki.service.render(opened.frontSource, opened.backSource);
    expect(anki.service.isStale(opened, anki.library.preamble()), isFalse);
    expect((opened.frontSvg, opened.backSvg), (fresh.front.svg, fresh.back.svg));
  });

  test('a missing header never rewrites cards', () async {
    final noteIds = await addCards(anki.service, 3);
    final before = fieldsSnapshot();
    anki.library.headerFile.deleteSync();
    final rerenderer = Rerenderer(anki.service);
    await expectLater(rerenderer.staleness(), throwsA(isA<HeaderMissingError>()));
    await expectLater(rerenderer.run(noteIds, apply: true), throwsA(isA<HeaderMissingError>()));
    await expectLater(
      anki.service.save(blankCard('new card', 'back')),
      throwsA(isA<HeaderMissingError>()),
    );
    expect(fieldsSnapshot(), before);
  });

  test('cards whitened by a header without page setup are repaired', () async {
    final noteId = (await anki.service.save(blankCard('plain card', 'back'))).noteId;
    const fullPage =
        '<svg viewBox="0 0 595.276 841.89" width="595.276pt" height="841.89pt">'
        '<path fill="#ffffff"/></svg>';
    anki.anki.notes[noteId]!.fields.addAll({
      'Front': fullPage,
      'Back': fullPage,
      'PreambleHash': 'made-without-page-setup',
    });
    final rerenderer = Rerenderer(anki.service);
    final stale = (await rerenderer.staleness()).staleNoteIds;
    expect(stale, [noteId]);
    await rerenderer.run(stale, apply: true);
    final front = anki.anki.notes[noteId]!.fields['Front']!;
    expect(front, isNot(contains('fill="#ffffff"')));
    expect(front, isNot(contains('width="595')));
  });
}
