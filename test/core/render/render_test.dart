import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:typki/core/domain/preamble.dart';
import 'package:typki/core/library/store.dart';
import 'package:typki/core/render/compiler.dart';
import 'package:typki/core/render/diagnostics.dart';
import 'package:typki/core/render/plain_text.dart';
import 'package:typki/core/render/svg_postprocess.dart';
import 'package:typki/core/render/typst_cli.dart';

import '../../support.dart';

const minimalSvg =
    '<svg viewBox="0 0 100 50" width="100pt" height="50pt" xmlns="http://www.w3.org/2000/svg">'
    '<path fill="#000000" stroke="#000000" d="M0 0"/><path fill="#ff0000" d="M1 1"/></svg>';

(double, double, Set<String>) pageSizeAndFills(String? svg) {
  final root = RegExp(r'<svg viewBox="0 0 ([\d.]+) ([\d.]+)"').firstMatch(svg!)!;
  return (
    double.parse(root.group(1)!),
    double.parse(root.group(2)!),
    {for (final match in RegExp(r'fill="(#[0-9a-f]+)"').allMatches(svg)) match.group(1)!},
  );
}

void main() {
  late Directory temporary;
  late Library library;
  late Renderer renderer;

  setUp(() async {
    temporary = Directory.systemTemp.createTempSync('typki-render-');
    library = testLibrary(temporary);
    renderer = await testRenderer(library);
  });
  tearDown(() => temporary.deleteSync(recursive: true));

  test('post-processing themes the ink and adds a description', () {
    expect(
      postprocessSvg(minimalSvg, 'a < b & c'),
      '<svg viewBox="0 0 100 50" width="100pt" height="50pt" xmlns="http://www.w3.org/2000/svg">'
      '<desc>a &lt; b &amp; c</desc>'
      '<path fill="currentColor" stroke="currentColor" d="M0 0"/><path fill="#ff0000" d="M1 1"/></svg>',
    );
  });

  test('plain text drops markup and code', () {
    const source =
        '#import "@preview/x:0.1.0"\n// note\n*Define* «term» \$x in RR\$ #defn[Term][body]';
    expect(plainTextFromSource(source), 'Define term x in RR Term body');
  });

  test('plain text keeps math operators and drops line markers', () {
    const source = '= Heading\n+ first item\n- second\n\$x^2 >= 0\$ and \$a + b = c\$';
    expect(plainTextFromSource(source), 'Heading first item second x 2 >= 0 and a + b = c');
  });

  test('plain text falls back to the source when a card is only code', () {
    expect(plainTextFromSource('#line(length: 1cm)'), isNotEmpty);
  });

  test('the renderer version names the Typst CLI and the pipeline', () {
    expect(renderer.rendererVersion, 'typst-cli-$pinnedTypstVersion+typki-$renderPipelineVersion');
  });

  test('a renderer cannot start without Typst', () {
    final missing = TypstCli('${temporary.path}/no-typst');
    expect(
      Renderer.start(missing, libraryRoot: library.root, fontDirectories: []),
      throwsA(isA<TypstMissingError>()),
    );
  });

  test('rendering uses the header and its macros', () async {
    final result = await renderer.renderSide(
      r'#defn[Field][$RRR$ is complete]',
      library.preamble(),
    );
    expect(result.ok, isTrue, reason: '${result.diagnostics}');
    expect(result.diagnostics, isEmpty);
    expect(result.svg, contains('<desc>'));
    expect(result.svg, isNot(contains('fill="#000000"')));
    expect(result.svg, contains('fill="currentColor"'));
  });

  test('rendering is deterministic', () async {
    const source = r'$ integral_0^1 x^2 dif x = 1/3 $';
    final first = await renderer.renderSide(source, library.preamble());
    final second = await renderer.renderSide(source, library.preamble());
    expect(first.svg, second.svg);
  });

  test('compiles started together all finish, in order', () async {
    final preamble = library.preamble();
    final results = await Future.wait([
      for (var index = 0; index < 5; index++) renderer.renderSide('card $index', preamble),
    ]);
    expect(results.map((result) => result.plainText), [for (var i = 0; i < 5; i++) 'card $i']);
    expect(results.every((result) => result.ok), isTrue);
  });

  test('an error in the card is reported at its line in the card, with hints', () async {
    final result = await renderer.renderSide(
      'fine line\n\$ undefinedthing(x) \$',
      library.preamble(),
    );
    expect(result.ok, isFalse);
    final error = result.errors.single;
    expect(error.inCard, isTrue);
    expect((error.line, error.column), (2, 3));
    expect(error.message, contains('unknown variable'));
    expect(error.hints, isNotEmpty);
  });

  test('an error in the header is reported in the header', () async {
    library.writeHeader('#set text(size: 12pt)\n#let broken = (\n');
    final result = await renderer.renderSide('hello', library.preamble());
    expect(result.ok, isFalse);
    expect(result.errors.first.file, 'header.typ');
    expect(result.errors.first.line, 2);
  });

  test('header errors keep their own line numbers', () async {
    library.writeHeader('#let fine = 1\n#let broken = nosuchthing\n');
    var diagnostic = (await renderer.renderSide('card', library.preamble())).errors.single;
    expect((diagnostic.file, diagnostic.line), ('header.typ', 2));
    library.writeHeader('#let fine = 1\n');
    diagnostic = (await renderer.renderSide(
      'first\n#nosuchthing',
      library.preamble(),
    )).errors.single;
    expect((diagnostic.file, diagnostic.line), (null, 2));
  });

  test('an error in another library file names that file', () async {
    File('${library.root.path}/broken.typ').writeAsStringSync('#let z = (\n');
    library.writeHeader('#include "broken.typ"\n');
    final error = (await renderer.renderSide('card', library.preamble())).errors.single;
    expect((error.file, error.line, error.column), ('broken.typ', 1, 10));
  });

  test('a warning does not stop a card', () async {
    final result = await renderer.renderSide('#text(font: "NoSuchFont")[a]', library.preamble());
    expect(result.ok, isTrue);
    expect(result.diagnostics.single.severity, Severity.warning);
    expect(result.diagnostics.single.inCard, isTrue);
  });

  test('macro changes are picked up', () async {
    final first = (await renderer.renderSide(r'$RRR$', library.preamble())).svg;
    library.writeHeader(library.readHeader().replaceAll('bb(R)', 'bb(C)'));
    final second = (await renderer.renderSide(r'$RRR$', library.preamble())).svg;
    expect(first, isNot(second));
  });

  test('without a message, a failed compile still says it failed', () {
    final diagnostics = parseDiagnostics(
      '',
      fallbackMessage: 'something failed',
      preambleLineCount: 4,
      libraryRoot: temporary,
    );
    expect(diagnostics.single.message, 'something failed');
    expect(diagnostics.single.line, isNull);
  });

  test('progress lines from a successful compile are not diagnostics', () {
    final diagnostics = parseDiagnostics(
      'downloading @preview/example:0.1.0\n',
      preambleLineCount: 4,
      libraryRoot: temporary,
    );
    expect(diagnostics, isEmpty);
  });

  test('the default header shrinks short cards and wraps long ones', () async {
    final fresh = Library(Directory('${temporary.path}/fresh'))..ensureLayout();
    final plain = await Renderer.start(fetchedTypst, libraryRoot: fresh.root, fontDirectories: []);
    final preamble = buildPreamble(defaultHeader, '');
    Future<double> widthOf(String source) async {
      final svg = (await plain.renderSide(source, preamble)).svg!;
      return double.parse(RegExp(r'width="([\d.]+)pt"').firstMatch(svg)!.group(1)!);
    }

    const fullWidthPt = 120 * 72 / 25.4 + 2 * 6;
    expect(await widthOf('Short.'), lessThan(fullWidthPt / 3));
    expect(((await widthOf('word ' * 80)) - fullWidthPt).abs(), lessThan(1));
  });

  test('stored SVG keeps translucent colors as Typst writes them', () async {
    final side = await renderer.renderSide('plain #highlight[marked]', library.preamble());
    expect(side.svg, contains('fill="#fffd11a1"'));
  });

  test('a header without page setup still gives a card-sized, transparent page', () async {
    for (final header in [
      '',
      '#set text(size: 9pt)\n',
      '// #set page(width: auto, height: auto, fill: none)\n',
    ]) {
      library.writeHeader(header);
      final (width, height, fills) = pageSizeAndFills(
        (await renderer.renderSide('Short.', library.preamble())).svg,
      );
      expect(width, lessThan(100), reason: header);
      expect(height, lessThan(40), reason: header);
      expect(fills, isNot(contains('#ffffff')), reason: header);
    }
  });

  test("the header's page setup overrides the built-in one", () async {
    library.writeHeader('#set page(width: 300pt, margin: 20pt, fill: white)\n');
    final (width, height, fills) = pageSizeAndFills(
      (await renderer.renderSide('Short.', library.preamble())).svg,
    );
    expect(width, 300);
    expect(height, greaterThan(40));
    expect(fills, contains('#ffffff'));
  });
}
