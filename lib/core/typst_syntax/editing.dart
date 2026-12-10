/// The editor's smart edits, as pure functions of the text and selection:
/// auto-closing pairs, wrapping a selection, indentation, comments and line
/// moves. Each returns the [Edit] to make, or null to let the keystroke through.
library;

import 'lexer.dart';

const indent = '  ';
const commentPrefix = '//';
const pairs = {'(': ')', '[': ']', '{': '}', r'$': r'$', '"': '"'};
const closers = {')', ']', '}'};
const symmetric = {r'$', '"'};
const markupWrappers = {'*': '*', '_': '_'};

/// A pair closes itself only before one of these (or at the end), so typing
/// `(` in front of a word does not add a stray `)`.
const autocloseBefore = {' ', '\t', '\n', ')', ']', '}', ',', ';', '.', ':', r'$'};

/// Replace [start] to [end] with [replacement], then select from
/// [selectionStart] to [selectionEnd] (offsets in the new text).
final class Edit {
  const Edit(this.start, this.end, this.replacement, this.selectionStart, this.selectionEnd);

  final int start;
  final int end;
  final String replacement;
  final int selectionStart;
  final int selectionEnd;

  String applyTo(String text) => text.replaceRange(start, end, replacement);
}

/// One change inside lines being edited together: at [start], remove
/// [removed] characters and insert [inserted].
typedef LineChange = (int start, int removed, String inserted);

int lineStart(String text, int position) =>
    position == 0 ? 0 : text.lastIndexOf('\n', position - 1) + 1;

int lineEnd(String text, int position) {
  final end = text.indexOf('\n', position);
  return end < 0 ? text.length : end;
}

String leadingWhitespace(String line) {
  var end = 0;
  while (end < line.length && (line[end] == ' ' || line[end] == '\t')) {
    end += 1;
  }
  return line.substring(0, end);
}

/// The whole lines a selection touches. A selection ending at the very start
/// of a line does not include that line.
(int, int) selectedLineRange(String text, int start, int end) {
  final last = end > start && end == lineStart(text, end) ? end - 1 : end;
  return (lineStart(text, start), lineEnd(text, last));
}

Edit? typeCharacter(String text, int start, int end, String character, Mode mode) {
  if (start != end) {
    final closer = pairs[character] ?? (mode == Mode.markup ? markupWrappers[character] : null);
    if (closer == null) return null;
    final wrapped = character + text.substring(start, end) + closer;
    return Edit(start, end, wrapped, start + 1, end + 1);
  }
  final previous = start > 0 ? text[start - 1] : '';
  final following = start < text.length ? text[start] : '';
  if (previous == r'\') return null;
  if (closers.contains(character) || symmetric.contains(character)) {
    final overtype =
        following == character &&
        (closers.contains(character) ||
            (character == r'$' && mode == Mode.math) ||
            (character == '"' && mode != Mode.markup));
    if (overtype) return Edit(start, start, '', start + 1, start + 1);
  }
  final closer = pairs[character];
  if (closer == null) return null;
  if (following.isNotEmpty && !autocloseBefore.contains(following)) return null;
  if (character == r'$' && mode == Mode.math) return null;
  if (character == '"' && (mode == Mode.markup || isWordCharacter(previous))) return null;
  return Edit(start, start, character + closer, start + 1, start + 1);
}

/// Backspace between an empty pair, like `(|)`, removes both halves.
Edit? deleteBackward(String text, int start, int end) {
  if (start != end || start == 0 || start >= text.length) return null;
  if (pairs[text[start - 1]] != text[start]) return null;
  return Edit(start - 1, start + 1, '', start - 1, start - 1);
}

/// Enter keeps the line's indentation, indents after an opening bracket, and
/// splits an empty pair onto its own lines.
Edit insertNewline(String text, int start, int end) {
  var lineIndent = leadingWhitespace(text.substring(lineStart(text, start), start));
  final previous = start > 0 ? text[start - 1] : '';
  final following = end < text.length ? text[end] : '';
  final opensBlock = previous.isNotEmpty && '([{'.contains(previous);
  if (opensBlock && following == pairs[previous]) {
    final inner = '\n$lineIndent$indent';
    return Edit(start, end, '$inner\n$lineIndent', start + inner.length, start + inner.length);
  }
  if (opensBlock) lineIndent += indent;
  final replacement = '\n$lineIndent';
  return Edit(start, end, replacement, start + replacement.length, start + replacement.length);
}

/// Where [position] ends up after [changes], which are in order.
int mapPosition(int position, List<LineChange> changes) {
  var shift = 0;
  for (final (changeStart, removed, inserted) in changes) {
    if (changeStart > position) break;
    if (changeStart + removed <= position) {
      shift += inserted.length - removed;
    } else {
      shift += changeStart - position;
    }
  }
  return position + shift;
}

Edit editLines(String text, int start, int end, List<LineChange> changes) {
  final (first, last) = selectedLineRange(text, start, end);
  final pieces = StringBuffer();
  var cursor = first;
  for (final (changeStart, removed, inserted) in changes) {
    pieces
      ..write(text.substring(cursor, changeStart))
      ..write(inserted);
    cursor = changeStart + removed;
  }
  pieces.write(text.substring(cursor, last));
  return Edit(
    first,
    last,
    pieces.toString(),
    mapPosition(start, changes),
    mapPosition(end, changes),
  );
}

/// Where each line the selection touches starts.
List<int> lineStarts(String text, int start, int end) {
  final (first, last) = selectedLineRange(text, start, end);
  final starts = [first];
  while (true) {
    final newline = text.indexOf('\n', starts.last);
    if (newline < 0 || newline >= last) return starts;
    starts.add(newline + 1);
  }
}

Edit toggleLineComment(String text, int start, int end) {
  final lines = [
    for (final position in lineStarts(text, start, end))
      (position, text.substring(position, lineEnd(text, position))),
  ];
  var filled = [
    for (final line in lines)
      if (line.$2.trim().isNotEmpty) line,
  ];
  if (filled.isEmpty) filled = lines;
  final commented = filled.every(
    (line) => line.$2.substring(leadingWhitespace(line.$2).length).startsWith(commentPrefix),
  );
  final List<LineChange> changes;
  if (commented) {
    changes = [
      for (final (position, line) in filled)
        (
          position + leadingWhitespace(line).length,
          commentPrefix.length +
              (line.substring(leadingWhitespace(line).length + commentPrefix.length).startsWith(' ')
                  ? 1
                  : 0),
          '',
        ),
    ];
  } else {
    final column = filled
        .map((line) => leadingWhitespace(line.$2).length)
        .reduce((a, b) => a < b ? a : b);
    changes = [for (final (position, _) in filled) (position + column, 0, '$commentPrefix ')];
  }
  return editLines(text, start, end, changes);
}

Edit indentLines(String text, int start, int end) => editLines(text, start, end, [
  for (final position in lineStarts(text, start, end))
    if (lineEnd(text, position) > position) (position, 0, indent),
]);

Edit outdentLines(String text, int start, int end) {
  final changes = <LineChange>[];
  for (final position in lineStarts(text, start, end)) {
    final line = text.substring(position, lineEnd(text, position));
    var removable = 0;
    while (removable < line.length && line[removable] == ' ') {
      removable += 1;
    }
    if (line.startsWith('\t')) {
      changes.add((position, 1, ''));
    } else if (removable > 0) {
      changes.add((position, removable < indent.length ? removable : indent.length, ''));
    }
  }
  return editLines(text, start, end, changes);
}

/// Swaps the selected lines with the line above or below, or null at the
/// first or last line.
Edit? moveLines(String text, int start, int end, {required bool upward}) {
  final (first, last) = selectedLineRange(text, start, end);
  final block = text.substring(first, last);
  if (upward) {
    if (first == 0) return null;
    final neighborStart = lineStart(text, first - 1);
    final neighbor = text.substring(neighborStart, first - 1);
    final shift = -(neighbor.length + 1);
    return Edit(neighborStart, last, '$block\n$neighbor', start + shift, end + shift);
  }
  if (last >= text.length) return null;
  final neighborEnd = lineEnd(text, last + 1);
  final neighbor = text.substring(last + 1, neighborEnd);
  final shift = neighbor.length + 1;
  final movedEnd = end + shift < text.length ? end + shift : text.length;
  return Edit(first, neighborEnd, '$neighbor\n$block', start + shift, movedEnd);
}

Edit duplicateLines(String text, int start, int end, {required bool upward}) {
  final (first, last) = selectedLineRange(text, start, end);
  final block = text.substring(first, last);
  final shift = upward ? 0 : block.length + 1;
  return Edit(first, last, '$block\n$block', start + shift, end + shift);
}

/// Deletes the selected lines and keeps the cursor's column on the line that
/// takes their place.
Edit deleteLines(String text, int start, int end) {
  final (first, last) = selectedLineRange(text, start, end);
  final column = start - lineStart(text, start);
  final (removalStart, removalEnd) = last < text.length
      ? (first, last + 1)
      : (first - 1 < 0 ? 0 : first - 1, last);
  final remaining = text.substring(0, removalStart) + text.substring(removalEnd);
  final targetLine = lineStart(remaining, first < remaining.length ? first : remaining.length);
  final lineEndOfTarget = lineEnd(remaining, targetLine);
  final target = targetLine + column < lineEndOfTarget ? targetLine + column : lineEndOfTarget;
  return Edit(removalStart, removalEnd, '', target, target);
}

/// The selection grown to whole lines, including the newline after the last.
(int, int) selectLines(String text, int start, int end) {
  final last = lineEnd(text, end) + 1;
  return (lineStart(text, start), last < text.length ? last : text.length);
}

/// Home goes to the line's first non-blank character, or to the very start
/// when already there.
int smartHome(String text, int position) {
  final start = lineStart(text, position);
  final firstCharacter =
      start + leadingWhitespace(text.substring(start, lineEnd(text, position))).length;
  return position == firstCharacter ? start : firstCharacter;
}

Edit insertLineAbove(String text, int position) {
  final start = lineStart(text, position);
  final lineIndent = leadingWhitespace(text.substring(start, lineEnd(text, position)));
  return Edit(start, start, '$lineIndent\n', start + lineIndent.length, start + lineIndent.length);
}
