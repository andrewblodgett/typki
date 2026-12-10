/// The preamble: what goes ahead of every card's source when it is compiled,
/// and the hash that records which preamble a stored card was rendered with.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Bumped when the way the preamble is built changes, so every card is
/// re-rendered. It is part of the hash, so changing it marks every card stale.
const preambleFormatVersion = 4;
const headerFilename = 'header.typ';

/// Compiled ahead of the header, so a header without its own page setup still
/// gives a card-sized, transparent page instead of Typst's default: a white
/// sheet of A4.
const cardPageSetup = '#set page(width: auto, height: auto, margin: 6pt, fill: none)\n';
final cardPageSetupLines = '\n'.allMatches(cardPageSetup).length;

const defaultHeader =
    '$cardPageSetup'
    r'''#set text(font: "New Computer Modern", size: 16pt)

#show math.equation.where(block: true): equation => layout(region => {
  let width = measure(equation).width
  if width > region.width { scale(region.width / width * 100%, reflow: true, equation) } else { equation }
})

#show: body => context {
  let max-width = 120mm
  block(width: calc.min(measure(body).width, max-width), body)
}

#let Definition(term, body) = [*Definition* (#term). #body]
#let Theorem(name, statement) = [*Theorem* (#name). #emph(statement)]
''';

class Preamble {
  const Preamble({required this.header, required this.hash, this.fontFingerprint = ''});

  final String header;
  final String hash;
  final String fontFingerprint;

  /// How many lines come before a card's own first line, so Typst's line
  /// numbers can be turned back into the card's.
  int get lineCount => cardPageSetupLines + '\n'.allMatches(header).length;

  String wrap(String cardSource) => cardPageSetup + header + cardSource;
}

String normalizedHeader(String headerText) =>
    headerText.endsWith('\n') || headerText.isEmpty ? headerText : '$headerText\n';

String computePreambleHash(String header, String fontFingerprint) {
  final input = 'format:$preambleFormatVersion\n${header}fonts:$fontFingerprint\n';
  return sha256.convert(utf8.encode(input)).toString().substring(0, 16);
}

Preamble buildPreamble(String headerText, String fontFingerprint) {
  final header = normalizedHeader(headerText);
  return Preamble(
    header: header,
    hash: computePreambleHash(header, fontFingerprint),
    fontFingerprint: fontFingerprint,
  );
}
