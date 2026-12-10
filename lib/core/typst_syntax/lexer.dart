/// A forgiving Typst lexer for the editor: it marks what to color and which
/// mode (markup, math or code) each part of a card is in. It never fails, since
/// a card being typed is almost never valid Typst.
///
/// Offsets are UTF-16 code units, the same as Dart strings and Flutter's text
/// fields.
library;

enum Mode { markup, math, code }

enum Kind {
  comment,
  keyword,
  function,
  variable,
  string,
  number,
  label,
  reference,
  escape,
  raw,
  link,
  shorthand,
  listMarker,
  delimiter,
  heading,
  strong,
  emph,
  mathDelimiter,
  mathText,
  mathSymbol,
  mathOperator,
}

/// Kinds that style a stretch of text other tokens sit inside.
const spanKinds = {Kind.heading, Kind.strong, Kind.emph};

final class Token {
  const Token(this.start, this.end, this.kind);

  final int start;
  final int end;
  final Kind kind;

  @override
  bool operator ==(Object other) =>
      other is Token && other.start == start && other.end == end && other.kind == kind;

  @override
  int get hashCode => Object.hash(start, end, kind);

  @override
  String toString() => 'Token($start, $end, ${kind.name})';
}

final class Region {
  const Region(this.start, this.end, this.mode);

  final int start;
  final int end;
  final Mode mode;
}

final class Lexed {
  const Lexed(this.tokens, this.regions);

  final List<Token> tokens;
  final List<Region> regions;

  /// The mode at [position]: that of the innermost region around it.
  Mode modeAt(int position) {
    var mode = Mode.markup;
    var bestStart = -1;
    for (final region in regions) {
      if (region.start <= position && position <= region.end && region.start >= bestStart) {
        bestStart = region.start;
        mode = region.mode;
      }
    }
    return mode;
  }
}

const declarationKeywords = {'let', 'set', 'show', 'import', 'include', 'context'};
const controlKeywords = {'if', 'for', 'while', 'return', 'break', 'continue'};
const statementKeywords = {...declarationKeywords, ...controlKeywords};
const keywords = {
  ...statementKeywords,
  ...{'else', 'in', 'as', 'not', 'and', 'or', 'none', 'auto', 'true', 'false'},
};

final _codeIdentifier = RegExp(r'[A-Za-z_][A-Za-z0-9_-]*');
final _mathIdentifier = RegExp(r'[A-Za-z][A-Za-z0-9]*(?:\.[A-Za-z][A-Za-z0-9]*)*');
final _number = RegExp(r'(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?(?:pt|mm|cm|in|em|fr|deg|rad|%)?');
final _mathNumber = RegExp(r'\d+(?:\.\d+)?');
final _label = RegExp(r'<[A-Za-z_][A-Za-z0-9_:.\-]*>');
final _reference = RegExp(r'@[A-Za-z_][A-Za-z0-9_:.\-]*[A-Za-z0-9_]');
final _url = RegExp(r'''https?://[^\s<>\[\]()"]+[^\s<>\[\]()".,;:!?]''');
final _heading = RegExp(r'=+(?=\s)');
final _listMarker = RegExp(r'(?:[-+]|\d+\.)(?=\s)');
final _escape = RegExp(r'\\(?:u\{[0-9A-Fa-f]*\}|.|\n)');
final _markupShorthand = RegExp(r'---|--|\.\.\.|~|-\?');
final _mathOperator = RegExp(
  r"<==>|<=>|==>|<==|-->|<--|->|<-|=>|<=|>=|!=|:=|::=|\.\.\.|\|\||[\^_/&']",
);
final _letterOrNumber = RegExp(r'^[\p{L}\p{N}]$', unicode: true);
final _asciiLetter = RegExp('^[A-Za-z]\$');
final _asciiDigit = RegExp('^[0-9]\$');
const _closerFor = {'(': ')', '[': ']', '{': '}'};

/// How deeply brackets may nest before the lexer stops. Real cards come
/// nowhere near it; it keeps pathological input from exhausting the stack.
const maxNesting = 400;

bool isWordCharacter(String character) => _letterOrNumber.hasMatch(character);

class _TooDeep implements Exception {}

class Lexer {
  Lexer(this.text) : length = text.length;

  final String text;
  final int length;
  var position = 0;
  var _depth = 0;
  final tokens = <Token>[];
  final regions = <Region>[];

  Lexed run() {
    try {
      markup(null);
    } on _TooDeep {
      // Keep what was lexed before the nesting got too deep.
    }
    return Lexed(List.unmodifiable(tokens), List.unmodifiable(regions));
  }

  String peek([int offset = 0]) {
    final index = position + offset;
    return index >= 0 && index < length ? text[index] : '';
  }

  bool _startsWith(String prefix, int index) => text.startsWith(prefix, index);

  void emit(int start, int end, Kind kind) {
    if (end > start) tokens.add(Token(start, end, kind));
  }

  bool emitMatch(RegExp pattern, Kind kind) {
    final match = pattern.matchAsPrefix(text, position);
    if (match == null || match.end == position) return false;
    emit(position, match.end, kind);
    position = match.end;
    return true;
  }

  void escape() {
    if (!emitMatch(_escape, Kind.escape)) position += 1; // a lone backslash at the very end
  }

  bool atLineStart() {
    var index = position - 1;
    while (index >= 0 && (text[index] == ' ' || text[index] == '\t')) {
      index -= 1;
    }
    return index < 0 || text[index] == '\n';
  }

  bool comment() {
    if (_startsWith('//', position)) {
      final newline = text.indexOf('\n', position);
      final end = newline < 0 ? length : newline;
      emit(position, end, Kind.comment);
      position = end;
      return true;
    }
    if (_startsWith('/*', position)) {
      var depth = 0;
      var index = position;
      while (index < length) {
        if (_startsWith('/*', index)) {
          depth += 1;
          index += 2;
        } else if (_startsWith('*/', index)) {
          depth -= 1;
          index += 2;
          if (depth == 0) break;
        } else {
          index += 1;
        }
      }
      emit(position, index, Kind.comment);
      position = index;
      return true;
    }
    return false;
  }

  void string() {
    final start = position;
    position += 1;
    while (position < length) {
      final character = text[position];
      if (character == r'\') {
        position += 2;
        continue;
      }
      position += 1;
      if (character == '"') break;
    }
    if (position > length) position = length;
    emit(start, position, Kind.string);
  }

  void raw() {
    final start = position;
    var fenceLength = 0;
    while (peek(fenceLength) == '`') {
      fenceLength += 1;
    }
    if (fenceLength == 2) {
      position += 2;
    } else {
      final end = text.indexOf('`' * fenceLength, position + fenceLength);
      position = end < 0 ? length : end + fenceLength;
    }
    emit(start, position, Kind.raw);
  }

  void markup(String? closer) {
    final regionStart = position;
    var bracketDepth = 0;
    int? strongStart;
    int? emphStart;
    int? headingEnd;
    while (position < length) {
      final character = text[position];
      if (headingEnd != null && position >= headingEnd) headingEnd = null;
      if (character == ']' && closer == ']' && bracketDepth == 0) break;
      if (character == '\n' && _startsWith('\n', position + 1)) {
        closeSpan(strongStart, Kind.strong);
        closeSpan(emphStart, Kind.emph);
        strongStart = emphStart = null;
      }
      if (comment()) continue;
      if (character == r'\') {
        escape();
        continue;
      }
      if (character == r'$') {
        math();
        continue;
      }
      if (character == '#') {
        embedded();
        continue;
      }
      if (character == '`') {
        raw();
        continue;
      }
      if (atLineStart()) {
        if (character == '=' && _heading.matchAsPrefix(text, position) != null) {
          final lineEnd = text.indexOf('\n', position);
          headingEnd = lineEnd < 0 ? length : lineEnd;
          emit(position, headingEnd, Kind.heading);
          emitMatch(_heading, Kind.listMarker);
          continue;
        }
        if (emitMatch(_listMarker, Kind.listMarker)) continue;
        if (character == '/' && peek(1) == ' ') {
          emit(position, position + 1, Kind.listMarker);
          position += 1;
          continue;
        }
      }
      if ((character == '*' || character == '_') && !insideWord()) {
        emit(position, position + 1, Kind.delimiter);
        position += 1;
        if (character == '*') {
          strongStart = toggleSpan(strongStart, Kind.strong);
        } else {
          emphStart = toggleSpan(emphStart, Kind.emph);
        }
        continue;
      }
      if (character == '<' && emitMatch(_label, Kind.label)) continue;
      if (character == '@' && !isWordCharacter(peek(-1)) && emitMatch(_reference, Kind.reference)) {
        continue;
      }
      if (character == 'h' && emitMatch(_url, Kind.link)) continue;
      if ('-.~'.contains(character) && emitMatch(_markupShorthand, Kind.shorthand)) continue;
      if (character == '[') {
        bracketDepth += 1;
      } else if (character == ']') {
        bracketDepth -= 1;
      }
      position += 1;
    }
    closeSpan(strongStart, Kind.strong);
    closeSpan(emphStart, Kind.emph);
    regions.add(Region(regionStart, position, Mode.markup));
  }

  bool insideWord() => isWordCharacter(peek(-1)) && isWordCharacter(peek(1));

  /// Starts a span at the current position, or ends the open one, returning
  /// the new start (null once closed).
  int? toggleSpan(int? spanStart, Kind kind) {
    if (spanStart == null) return position;
    emit(spanStart, position - 1, kind);
    return null;
  }

  void closeSpan(int? spanStart, Kind kind) {
    if (spanStart != null) emit(spanStart, position, kind);
  }

  void math() {
    emit(position, position + 1, Kind.mathDelimiter);
    position += 1;
    final regionStart = position;
    while (position < length) {
      final character = text[position];
      if (character == r'$') break;
      if (comment()) continue;
      if (character == r'\') {
        escape();
        continue;
      }
      if (character == '"') {
        string();
        continue;
      }
      if (character == '#') {
        embedded();
        continue;
      }
      if (_asciiLetter.hasMatch(character)) {
        mathIdentifier();
        continue;
      }
      if (_asciiDigit.hasMatch(character) && emitMatch(_mathNumber, Kind.number)) continue;
      if (emitMatch(_mathOperator, Kind.mathOperator)) continue;
      position += 1;
    }
    regions.add(Region(regionStart, position, Mode.math));
    if (position < length) {
      emit(position, position + 1, Kind.mathDelimiter);
      position += 1;
    }
  }

  void mathIdentifier() {
    final match = _mathIdentifier.matchAsPrefix(text, position)!;
    final (start, end) = (match.start, match.end);
    final Kind kind;
    if (end - start == 1) {
      kind = Kind.mathText;
    } else if (_startsWith('(', end)) {
      kind = Kind.function;
    } else {
      kind = Kind.mathSymbol;
    }
    emit(start, end, kind);
    position = end;
  }

  void embedded() {
    final start = position;
    position += 1;
    final character = peek();
    final regionStart = position;
    final identifier = _codeIdentifier.matchAsPrefix(text, position);
    if (identifier != null) {
      final name = _trimTrailingHyphens(identifier.group(0)!);
      if (statementKeywords.contains(name)) {
        emit(start, position + name.length, Kind.keyword);
        position += name.length;
        statement(name);
      } else if (keywords.contains(name)) {
        emit(start, position + name.length, Kind.keyword);
        position += name.length;
      } else {
        emit(start, start + 1, identifierKind(position + name.length));
        identifierChain();
      }
    } else if (character.isNotEmpty && '({['.contains(character)) {
      emit(start, start + 1, Kind.keyword);
      block(character);
      postfixChain();
    } else if (character == '"') {
      string();
    } else if (_asciiDigit.hasMatch(character)) {
      emitMatch(_number, Kind.number);
    } else {
      return;
    }
    regions.add(Region(regionStart, position, Mode.code));
  }

  Kind identifierKind(int end) =>
      _startsWith('(', end) || _startsWith('[', end) ? Kind.function : Kind.variable;

  void identifierChain() {
    while (true) {
      final identifier = _codeIdentifier.matchAsPrefix(text, position);
      if (identifier == null) return;
      final end = position + _trimTrailingHyphens(identifier.group(0)!).length;
      emit(position, end, identifierKind(end));
      position = end;
      postfixChain();
      if (peek() == '.' && _codeIdentifier.matchAsPrefix(text, position + 1) != null) {
        position += 1;
        continue;
      }
      return;
    }
  }

  void postfixChain() {
    while (peek() == '(' || peek() == '[') {
      block(peek());
    }
  }

  void block(String opener) {
    if (++_depth > maxNesting) throw _TooDeep();
    position += 1;
    if (opener == '[') {
      markup(']');
    } else {
      code(_closerFor[opener]!);
    }
    if (peek() == _closerFor[opener]) position += 1;
    _depth -= 1;
  }

  void statement(String keyword) {
    final regionStart = position;
    while (position < length) {
      final character = text[position];
      if (character == '\n' || character == ';' || character == ']') break;
      if (character == '[' || character == '{') {
        block(character);
        if (!continuesWithElse()) break;
        continue;
      }
      if (character == '(' && keyword == 'set') {
        block(character);
        if (!_startsWith(' if', position)) break;
        continue;
      }
      codeElement();
    }
    regions.add(Region(regionStart, position, Mode.code));
  }

  bool continuesWithElse() {
    var index = position;
    while (index < length && index < position + 64 && (text[index] == ' ' || text[index] == '\t')) {
      index += 1;
    }
    return _startsWith('else', index);
  }

  void code(String closer) {
    final regionStart = position;
    while (position < length) {
      final character = text[position];
      if (character == closer || ')]}'.contains(character)) break;
      codeElement();
    }
    regions.add(Region(regionStart, position, Mode.code));
  }

  void codeElement() {
    final character = text[position];
    if (comment()) return;
    if (character == '"') {
      string();
      return;
    }
    if (character == r'$') {
      math();
      return;
    }
    if ('([{'.contains(character)) {
      block(character);
      return;
    }
    if (character == '<' && emitMatch(_label, Kind.label)) return;
    if (emitMatch(_number, Kind.number)) return;
    final identifier = _codeIdentifier.matchAsPrefix(text, position);
    if (identifier != null) {
      final name = _trimTrailingHyphens(identifier.group(0)!);
      final end = position + name.length;
      emit(position, end, keywords.contains(name) ? Kind.keyword : identifierKind(end));
      position = end;
      return;
    }
    if (_startsWith('=>', position)) {
      emit(position, position + 2, Kind.keyword);
      position += 2;
      return;
    }
    position += 1;
  }
}

String _trimTrailingHyphens(String identifier) {
  var end = identifier.length;
  while (end > 1 && identifier[end - 1] == '-') {
    end -= 1;
  }
  return identifier.substring(0, end);
}

/// The texts lexed most recently, since the editor asks about the same text
/// several times per keystroke (highlighting, completion, brackets).
final _recent = <String, Lexed>{};
const _recentLimit = 8;

Lexed lex(String text) {
  final cached = _recent.remove(text);
  final lexed = cached ?? Lexer(text).run();
  _recent[text] = lexed;
  if (_recent.length > _recentLimit) _recent.remove(_recent.keys.first);
  return lexed;
}
