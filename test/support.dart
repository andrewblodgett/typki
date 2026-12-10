/// What many tests share: a library with test macros, and a renderer on the
/// pinned Typst from tool/fetch_typst.sh.
library;

import 'dart:io';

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
