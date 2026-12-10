/// What many tests share: a library with test macros, and a renderer on the
/// pinned Typst from tool/fetch_typst.sh.
library;

import 'dart:io';

import 'package:typki/core/anki/ankiconnect.dart';
import 'package:typki/core/anki/fake_anki.dart';
import 'package:typki/core/card_service.dart';
import 'package:typki/core/library/store.dart';
import 'package:typki/core/render/compiler.dart';
import 'package:typki/core/render/typst_cli.dart';

const testMacros = r'''#let RRR = $bb(R)$
#let defn(term, body) = [*#term.* #body]
''';

/// The pinned binary. Absolute, because a compile runs in the library folder.
final fetchedTypst = TypstCli(File('.typst/typst').absolute.path);

/// A library in [parent] with the default header plus [testMacros].
Library testLibrary(Directory parent) {
  final library = Library(Directory('${parent.path}/library'))..ensureLayout();
  library.writeHeader(library.readHeader() + testMacros);
  return library;
}

Future<Renderer> testRenderer(Library library) => Renderer.start(
  fetchedTypst,
  libraryRoot: library.root,
  fontDirectories: [library.fontsDirectory],
);

/// A card service on a fresh library, talking to a fake AnkiConnect over
/// HTTP, with the note type already made. Close [fakeAnki] when done.
final class TestAnki {
  TestAnki._(this.fakeAnki, this.gateway, this.service);

  static Future<TestAnki> start(Directory parent, {AnkiConnectGateway? gateway}) async {
    final fakeAnki = await FakeAnkiConnect.start();
    final library = testLibrary(parent);
    final ankiGateway =
        gateway ?? AnkiConnectGateway(url: fakeAnki.url, timeout: const Duration(seconds: 5));
    final service = CardService(ankiGateway, library, await testRenderer(library));
    await service.createNoteType();
    return TestAnki._(fakeAnki, ankiGateway, service);
  }

  final FakeAnkiConnect fakeAnki;
  final AnkiConnectGateway gateway;
  final CardService service;

  FakeAnki get anki => fakeAnki.anki;
  Library get library => service.library;
}

/// Replaces the test header's `defn` macro with [definition].
void replaceDefn(Library library, String definition) {
  final lines = library.readHeader().split('\n').where((line) => !line.startsWith('#let defn'));
  library.writeHeader('${lines.join('\n')}\n$definition\n');
}
