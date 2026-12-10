/// Building Anki search queries safely from text the user typed.
library;

const _searchSpecialCharacters = [r'\', '"', '*', '_'];

String escapeSearchText(String text) {
  var escaped = text;
  for (final character in _searchSpecialCharacters) {
    escaped = escaped.replaceAll(character, '\\$character');
  }
  return escaped;
}

/// A `"key:value"` term matching [value] exactly, wildcards included.
String quotedTerm(String key, String value) => '"$key:${escapeSearchText(value)}"';
