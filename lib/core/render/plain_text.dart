/// The words on a card without the markup, which Anki keeps for searching and
/// screen readers (in the SVG's description).
library;

final _blockComment = RegExp(r'/\*.*?\*/', dotAll: true);
final _lineComment = RegExp(r'(?<!:)//.*$', multiLine: true);
final _codeLine = RegExp(r'^\s*#(import|include|let|set|show)\b.*$', multiLine: true);
final _codeBlockCall = RegExp(r'#[\p{L}\p{N}_.-]+\(\{.*?\}\)', dotAll: true, unicode: true);
final _hashIdentifier = RegExp(r'#[\p{L}\p{N}_.-]+', unicode: true);
final _lineStartMarker = RegExp(r'^\s*(=+|[-+]|\d+\.|/)\s+', multiLine: true);
final _markupPunctuation = RegExp(r'[\[\]$*_{}()\\^]');
final _placeholderGuillemets = RegExp('[«»]');
final _whitespace = RegExp(r'\s+');

String plainTextFromSource(String source) {
  final text = source
      .replaceAll(_blockComment, ' ')
      .replaceAll(_lineComment, ' ')
      .replaceAll(_codeLine, ' ')
      .replaceAll(_codeBlockCall, ' ')
      .replaceAll(_hashIdentifier, ' ')
      .replaceAll(_lineStartMarker, ' ')
      .replaceAll(_markupPunctuation, ' ')
      .replaceAll(_placeholderGuillemets, '')
      .replaceAll(_whitespace, ' ')
      .trim();
  return text.isNotEmpty ? text : source.replaceAll(_whitespace, ' ').trim();
}
