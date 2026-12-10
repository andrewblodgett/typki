import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:typki/core/domain/card.dart';
import 'package:typki/core/domain/preamble.dart';
import 'package:typki/core/library/drafts.dart';
import 'package:typki/core/library/store.dart';

void main() {
  late Directory temporary;

  setUp(() => temporary = Directory.systemTemp.createTempSync('typki-library-'));
  tearDown(() => temporary.deleteSync(recursive: true));

  Library newLibrary([String name = 'library']) =>
      Library(Directory('${temporary.path}/$name'))..ensureLayout();

  test('a new library gets the default header', () {
    final library = newLibrary('fresh');
    expect(library.readHeader(), defaultHeader);
    expect(library.fontsDirectory.existsSync(), isTrue);
  });

  test('an existing header is never overwritten', () {
    final library = Library(temporary)..writeHeader('#set text(size: 9pt)\n');
    library.ensureLayout();
    expect(library.readHeader(), '#set text(size: 9pt)\n');
  });

  test('editing the header changes the hash', () {
    final library = newLibrary();
    final before = library.preamble().hash;
    library.writeHeader('${library.readHeader()}#let other = 1\n');
    expect(library.preamble().hash, isNot(before));
  });

  test('adding a font changes the hash', () {
    final library = newLibrary();
    final before = library.preamble().hash;
    File('${library.fontsDirectory.path}/Custom.ttf')
        .writeAsBytesSync('not really a font'.codeUnits);
    expect(library.preamble().hash, isNot(before));
  });

  test('the font fingerprint matches the Python app', () {
    final library = newLibrary();
    final fonts = library.fontsDirectory.path;
    Directory('$fonts/a').createSync();
    File('$fonts/b.ttf').writeAsStringSync('bee');
    File('$fonts/a/c.otf').writeAsStringSync('see');
    File('$fonts/a-d.TTF').writeAsStringSync('dee');
    File('$fonts/notes.txt').writeAsStringSync('ignored');
    expect(library.fontFiles().map((file) => file.path.substring(fonts.length + 1)), [
      'a/c.otf',
      'a-d.TTF',
      'b.ttf',
    ]);
    // Computed by typki.library.store.Library.font_fingerprint in the Python app.
    expect(library.fontFingerprint(), 'a110a05b70e008e7');
  });

  test('a missing header file is an error, not an empty header', () {
    final library = newLibrary();
    library.headerFile.deleteSync();
    expect(library.readHeader(), '');
    expect(library.preamble, throwsA(isA<HeaderMissingError>()));
  });

  test('a draft survives a round trip', () {
    final store = DraftStore(File('${temporary.path}/state/draft.json'));
    expect(store.load(), isNull);
    final draft = CardDraft(
      deckName: 'Deck',
      templateName: 'definition',
      tags: ['a', 'b'],
      front: 'front «x»',
      back: 'back',
      noteId: 42,
    );
    store.save(draft);
    expect(draftToJson(store.load()!), draftToJson(draft));
  });

  test('drafts the Python app wrote still open', () {
    final file = File('${temporary.path}/draft.json')
      ..writeAsStringSync('''{
  "deck_name": "Analysis",
  "template_name": "Theorem",
  "tags": ["Theorem", "épsilon"],
  "front": "#Theorem[«name»][«statement»]",
  "back": "",
  "source_id": "7a1c0b2e-7d36-4a43-9a8c-2f5b8d1f9e10",
  "note_id": null
}''');
    final draft = readDraft(file)!;
    expect(draft.deckName, 'Analysis');
    expect(draft.tags, ['Theorem', 'épsilon']);
    expect(draft.sourceId, '7a1c0b2e-7d36-4a43-9a8c-2f5b8d1f9e10');
    expect(draft.noteId, isNull);
  });

  test('a file that is not a draft reads as none', () {
    final file = File('${temporary.path}/broken.json')..writeAsStringSync('{"front": 3');
    expect(readDraft(file), isNull);
    file.writeAsStringSync('{"front": "no deck"}');
    expect(readDraft(file), isNull);
  });

  test('the outbox keeps the latest version of each card, oldest first', () async {
    final outbox = DraftFolder(Directory('${temporary.path}/outbox'));
    expect(outbox.drafts(), isEmpty);
    expect(outbox.count(), 0);
    CardDraft card(String front, [String? sourceId]) => CardDraft(
      deckName: 'Deck',
      templateName: '',
      tags: [],
      front: front,
      back: '',
      sourceId: sourceId,
    );
    final first = card('first');
    final second = card('second');
    outbox.put(first);
    // Modification times order the folder, so let the clock move between writes.
    await Future<void>.delayed(const Duration(milliseconds: 20));
    outbox.put(second);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    outbox.put(card('first edited', first.sourceId));
    expect(outbox.drafts().map((draft) => draft.front), ['second', 'first edited']);
    outbox.remove(second.sourceId);
    expect(outbox.count(), 1);
  });
}
