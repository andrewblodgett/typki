/// What Typki does to Typst's SVG before storing it.
library;

final _typstBlack = RegExp(r'(fill|stroke)="#000000"');

/// Makes Typst's default black follow the theme: Anki's card CSS and the
/// app's preview both set currentColor to the theme's text color.
String themeColors(String svg) =>
    svg.replaceAllMapped(_typstBlack, (match) => '${match.group(1)}="currentColor"');

/// [svg] with themed colors and, as its description, the card's [plainText].
String postprocessSvg(String svg, String plainText) {
  final themed = themeColors(svg);
  final openingTagEnd = themed.indexOf('>') + 1;
  final description = plainText.isEmpty ? '' : '<desc>${escapeXml(plainText)}</desc>';
  return themed.substring(0, openingTagEnd) + description + themed.substring(openingTagEnd);
}

String escapeXml(String text) =>
    text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
