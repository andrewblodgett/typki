/// The colors of Typst code: those of COSMIC's own editor and terminal, from
/// System76's cosmic-syntax-theme.
library;

import 'dart:ui';

class CodeColors {
  const CodeColors({
    required this.keyword,
    required this.function,
    required this.string,
    required this.number,
    required this.math,
    required this.heading,
  });

  final Color keyword;
  final Color function;
  final Color string;

  /// Numbers, labels and references.
  final Color number;
  final Color math;

  /// Headings, and symbols in math.
  final Color heading;

  static const onDark = CodeColors(
    keyword: Color(0xffd68eff),
    function: Color(0xff7db1da),
    string: Color(0xff97d5a0),
    number: Color(0xffff8985),
    math: Color(0xff49bac8),
    heading: Color(0xfffae365),
  );

  static const onLight = CodeColors(
    keyword: Color(0xff7a28a9),
    function: Color(0xff054b6f),
    string: Color(0xff235d34),
    number: Color(0xff9d2329),
    math: Color(0xff005c5d),
    heading: Color(0xff714b00),
  );
}
