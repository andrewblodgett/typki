/// The text of a Typst editor, drawn with syntax colors, «placeholders»,
/// squiggles under compile errors, and the bracket matching the one at the
/// caret.
library;

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/widgets.dart';

import '../../core/domain/template.dart';
import '../../core/render/diagnostics.dart';
import '../../core/typst_syntax/editing.dart';
import '../../core/typst_syntax/highlight.dart';
import '../../core/typst_syntax/lexer.dart';
import '../code_colors.dart';

const _brackets = {'(': ')', '[': ']', '{': '}'};
final _closers = {for (final MapEntry(:key, :value) in _brackets.entries) value: key};

/// How far to look for a matching bracket, so a huge header stays fast.
const bracketScanLimit = 20000;

/// The style a token kind adds in [look].
TextStyle kindStyle(Kind kind, Look look) {
  final code = look.colors.isDark ? CodeColors.onDark : CodeColors.onLight;
  return switch (kind) {
    Kind.comment => TextStyle(color: look.colors.detail, fontStyle: FontStyle.italic),
    Kind.keyword ||
    Kind.escape ||
    Kind.shorthand ||
    Kind.mathOperator => TextStyle(color: code.keyword),
    Kind.function || Kind.variable => TextStyle(color: code.function),
    Kind.string || Kind.raw => TextStyle(color: code.string),
    Kind.number || Kind.label || Kind.reference => TextStyle(color: code.number),
    Kind.link => TextStyle(color: code.function, decoration: TextDecoration.underline),
    Kind.listMarker => TextStyle(color: code.keyword, fontWeight: FontWeight.bold),
    Kind.delimiter => TextStyle(color: look.colors.detail),
    Kind.heading => TextStyle(color: code.heading, fontWeight: FontWeight.bold),
    Kind.strong => const TextStyle(fontWeight: FontWeight.bold),
    Kind.emph => const TextStyle(fontStyle: FontStyle.italic),
    Kind.mathDelimiter => TextStyle(color: code.math, fontWeight: FontWeight.bold),
    Kind.mathText => TextStyle(color: code.math),
    Kind.mathSymbol => TextStyle(color: code.heading),
  };
}

/// A part of the text drawn with an extra style on top of its syntax color.
typedef StyleOverlay = (int start, int end, TextStyle style);

class TypstController extends TextEditingController {
  TypstController({super.text}) {
    addListener(_findBrackets);
  }

  List<Diagnostic> _diagnostics = const [];
  (int, int)? _bracketPair;

  /// Underlines the compile errors and warnings that are in this text.
  set diagnostics(List<Diagnostic> diagnostics) {
    _diagnostics = diagnostics;
    notifyListeners();
  }

  (int, int)? get bracketPair => _bracketPair;

  final _styleCache = <(Kind, Set<Kind>), TextStyle>{};

  /// The look the cached styles are for.
  Look? _cachedLook;

  TextStyle _styleFor(StyledRange range, Look look) =>
      _styleCache.putIfAbsent((range.kind, range.enclosing), () {
        var style = const TextStyle();
        for (final enclosing in range.enclosing) {
          style = style.merge(kindStyle(enclosing, look));
        }
        return style.merge(kindStyle(range.kind, look));
      });

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final look = Look.of(context);
    if (!identical(look, _cachedLook)) {
      _cachedLook = look;
      _styleCache.clear();
    }
    final colors = look.colors;
    final source = text;
    final overlays = <StyleOverlay>[
      for (final (start, end) in placeholderSpans(source))
        (
          start,
          end,
          TextStyle(
            color: colors.warning,
            backgroundColor: colors.warning.withValues(alpha: 48 / 255),
          ),
        ),
      for (final (start, end, severity) in _diagnosticSpans(source))
        (
          start,
          end,
          TextStyle(
            decoration: TextDecoration.underline,
            decorationStyle: TextDecorationStyle.wavy,
            decorationColor: severity == Severity.error ? colors.error : colors.warning,
          ),
        ),
      if (_bracketPair case (final first, final second)) ...[
        for (final index in [first, second])
          (index, index + 1, TextStyle(backgroundColor: colors.accent.withValues(alpha: 70 / 255))),
      ],
      if (withComposing && value.isComposingRangeValid)
        (
          value.composing.start,
          value.composing.end,
          const TextStyle(decoration: TextDecoration.underline),
        ),
    ];
    return TextSpan(style: style, children: _spans(source, overlays, look));
  }

  List<TextSpan> _spans(String source, List<StyleOverlay> overlays, Look look) {
    final ranges = styledRanges(lex(source).tokens);
    // Headings, strong and emphasized text lie under the tokens inside them,
    // which come in order and never overlap.
    final spanRanges = [
      for (final range in ranges)
        if (spanKinds.contains(range.kind)) range,
    ];
    final tokens = ranges.sublist(spanRanges.length);
    final boundaries = <int>{0, source.length};
    for (final range in ranges) {
      boundaries
        ..add(range.start)
        ..add(range.end);
    }
    for (final (start, end, _) in overlays) {
      boundaries
        ..add(start.clamp(0, source.length))
        ..add(end.clamp(0, source.length));
    }
    final points = boundaries.toList()..sort();
    final spans = <TextSpan>[];
    var tokenIndex = 0;
    for (var index = 0; index + 1 < points.length; index++) {
      final (start, end) = (points[index], points[index + 1]);
      if (start == end) continue;
      while (tokenIndex < tokens.length && tokens[tokenIndex].end <= start) {
        tokenIndex++;
      }
      var style = const TextStyle();
      if (tokenIndex < tokens.length && tokens[tokenIndex].start <= start) {
        style = _styleFor(tokens[tokenIndex], look);
      } else {
        for (final range in spanRanges) {
          if (range.start <= start && end <= range.end) style = style.merge(_styleFor(range, look));
        }
      }
      for (final (overlayStart, overlayEnd, overlayStyle) in overlays) {
        if (overlayStart <= start && end <= overlayEnd) style = style.merge(overlayStyle);
      }
      spans.add(TextSpan(text: source.substring(start, end), style: style));
    }
    return spans;
  }

  /// Where each placed diagnostic is: the word at its line and column, or
  /// one character.
  Iterable<(int, int, Severity)> _diagnosticSpans(String source) sync* {
    for (final diagnostic in _diagnostics) {
      final (line, column) = (diagnostic.line, diagnostic.column);
      if (!diagnostic.inCard || line == null) continue;
      final start = offsetOf(source, line, column ?? 1);
      var end = start;
      while (end < source.length && RegExp(r'[\w-]').hasMatch(source[end])) {
        end++;
      }
      if (end == start) end = (start + 1).clamp(0, source.length);
      if (end == start) continue;
      yield (start, end, diagnostic.severity);
    }
  }

  /// The selection, as (start, end) with start first.
  (int, int) get selectedRange {
    final selection = value.selection;
    if (!selection.isValid) return (text.length, text.length);
    return (selection.start, selection.end);
  }

  void select(int anchor, [int? extent]) => value = value.copyWith(
    selection: TextSelection(baseOffset: anchor, extentOffset: extent ?? anchor),
    composing: TextRange.empty,
  );

  /// Applies [edit] as one change, which undo takes back in one step.
  void applyEdit(Edit edit) {
    value = TextEditingValue(
      text: edit.applyTo(text),
      selection: TextSelection(baseOffset: edit.selectionStart, extentOffset: edit.selectionEnd),
    );
  }

  /// Shows [source] with its first «placeholder» selected, as a new card
  /// from a template starts.
  void setSource(String source) {
    value = TextEditingValue(
      text: source,
      selection: TextSelection.collapsed(offset: source.length),
    );
    selectPlaceholder(forward: true, from: 0);
  }

  /// Selects the next (or previous) «placeholder» after (or before) the
  /// selection or [from], wrapping around. False when there is none.
  bool selectPlaceholder({required bool forward, int? from}) {
    final spans = placeholderSpans(text);
    if (spans.isEmpty) return false;
    final (start, end) = selectedRange;
    final anchor = from ?? (forward ? end : start);
    final (spanStart, spanEnd) = forward
        ? spans.firstWhere((span) => span.$1 >= anchor, orElse: () => spans.first)
        : spans.lastWhere((span) => span.$2 <= anchor, orElse: () => spans.last);
    select(spanStart, spanEnd);
    return true;
  }

  /// Puts the caret at [line] and [column], counted from 1.
  void jumpTo(int line, int column) => select(offsetOf(text, line, column));

  void _findBrackets() {
    final selection = value.selection;
    final pair = selection.isValid && selection.isCollapsed
        ? matchingBracketPair(text, selection.extentOffset)
        : null;
    if (pair != _bracketPair) {
      _bracketPair = pair;
      notifyListeners();
    }
  }
}

/// The offset of [line] and [column], both counted from 1, clamped to the text.
int offsetOf(String text, int line, int column) {
  var start = 0;
  for (var current = 1; current < line; current++) {
    final next = text.indexOf('\n', start);
    if (next < 0) return text.length;
    start = next + 1;
  }
  final end = text.indexOf('\n', start);
  final lineLength = (end < 0 ? text.length : end) - start;
  return start + (column - 1).clamp(0, lineLength);
}

/// The bracket just before or at [position] and its partner, if both exist.
(int, int)? matchingBracketPair(String text, int position) {
  for (final candidate in [position - 1, position]) {
    if (candidate < 0 || candidate >= text.length) continue;
    final character = text[candidate];
    if (!_brackets.containsKey(character) && !_closers.containsKey(character)) continue;
    final partner = findMatchingBracket(text, candidate);
    if (partner != null) return (candidate, partner);
  }
  return null;
}

int? findMatchingBracket(String text, int position) {
  final character = text[position];
  final opening = _brackets.containsKey(character);
  final target = opening ? _brackets[character]! : _closers[character]!;
  final step = opening ? 1 : -1;
  final limit = opening
      ? (position + bracketScanLimit).clamp(0, text.length)
      : (position - bracketScanLimit).clamp(-1, text.length);
  var depth = 0;
  for (var index = position; index != limit; index += step) {
    final current = text[index];
    if (current == character) {
      depth++;
    } else if (current == target) {
      depth--;
      if (depth == 0) return index;
    }
  }
  return null;
}
