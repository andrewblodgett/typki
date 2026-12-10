/// `typki --diagnose`: what to look at first when cards look wrong, and what
/// to paste into a bug report. It shows the header, and how the newest cards
/// are stored in Anki next to how they compile now.
library;

import 'dart:convert';

import 'anki/gateway.dart';
import 'anki/note_type.dart' as note_type;
import 'card_service.dart';
import 'library/store.dart';
import 'render/compiler.dart';
import 'render/typst_cli.dart';
import 'version.dart';

const recentNotes = 3;
const sourcePreviewLength = 100;
final _svgRoot = RegExp(r'<svg viewBox="0 0 ([\d.]+) ([\d.]+)"');
const _whiteFill = 'fill="#ffffff"';
const testCard = r'test $x^2$';

String describeSvg(String? svg) {
  if (svg == null || svg.isEmpty) return 'nothing';
  final root = _svgRoot.matchAsPrefix(svg);
  if (root == null) {
    return 'not a Typki SVG, starts ${jsonEncode(svg.substring(0, svg.length < 60 ? svg.length : 60))}';
  }
  final width = double.parse(root.group(1)!).round();
  final height = double.parse(root.group(2)!).round();
  return '${width}x${height}pt, white fill: ${svg.contains(_whiteFill) ? 'True' : 'False'}, '
      '${svg.length} characters';
}

List<String> headerSection(Library library) {
  if (!library.headerFile.existsSync()) return ['header: ${library.headerFile.path} is MISSING'];
  final header = library.readHeader();
  return [
    'header: ${library.headerFile.path} (${header.length} characters)',
    header.replaceFirst(RegExp(r'\n+$'), ''),
    '(end of header)',
  ];
}

Future<List<String>> ankiSection(Library library, AnkiGateway gateway, Renderer renderer) async {
  final preamble = library.preamble();
  final lines = [
    'compiled now, test card: ${describeSvg((await renderer.renderSide(testCard, preamble)).svg)}',
    'current header hash: ${preamble.hash}, renderer: ${renderer.rendererVersion}',
  ];
  final noteIds = (await gateway.findNotes(noteTypeQuery()))..sort((a, b) => b.compareTo(a));
  lines.add('Typki notes in Anki: ${noteIds.length}');
  for (final record in await gateway.notesInfo(noteIds.take(recentNotes).toList())) {
    final fields = record.fields;
    final source = fields[note_type.frontSourceField] ?? '';
    final fresh = await renderer.renderSide(source, preamble);
    final preview = source.length < sourcePreviewLength
        ? source
        : source.substring(0, sourcePreviewLength);
    lines.addAll([
      'note ${record.noteId} in ${jsonEncode(record.deckName)}',
      '  front source: ${jsonEncode(preview)}',
      '  stored in Anki: ${describeSvg(fields[note_type.frontField])}',
      '  stored with: ${fields[note_type.preambleHashField]}, '
          '${fields[note_type.rendererVersionField]}',
      '  compiled now: ${describeSvg(fresh.svg)}, '
          'errors: ${jsonEncode([for (final error in fresh.errors) error.message])}',
    ]);
  }
  return lines;
}

Future<String> diagnosticReport(Library library, AnkiGateway gateway, TypstCli typst) async {
  final lines = [
    'typki $typkiVersion, typst ${await typst.version() ?? 'not found at ${typst.executable}'}',
    'library: ${library.root.path}',
    ...headerSection(library),
  ];
  try {
    final renderer = await Renderer.start(
      typst,
      libraryRoot: library.root,
      fontDirectories: [library.fontsDirectory],
    );
    lines.addAll(await ankiSection(library, gateway, renderer));
  } on AnkiError catch (error) {
    lines.add('stopped: $error');
  } on HeaderMissingError catch (error) {
    lines.add('stopped: $error');
  } on TypstMissingError catch (error) {
    lines.add('stopped: $error');
  }
  return lines.join('\n');
}
