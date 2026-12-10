/// Turns tokens into ranges for the editor to color. A token inside a heading,
/// strong or emphasized span knows it, so it can be bold or italic as well as
/// colored.
library;

import 'lexer.dart';

final class StyledRange {
  const StyledRange(this.start, this.end, this.kind, [this.enclosing = const {}]);

  final int start;
  final int end;
  final Kind kind;

  /// The span kinds (heading, strong, emphasis) this range sits inside.
  final Set<Kind> enclosing;

  @override
  bool operator ==(Object other) =>
      other is StyledRange &&
      other.start == start &&
      other.end == end &&
      other.kind == kind &&
      other.enclosing.length == enclosing.length &&
      other.enclosing.containsAll(enclosing);

  @override
  int get hashCode => Object.hash(start, end, kind, Object.hashAllUnordered(enclosing));

  @override
  String toString() => 'StyledRange($start, $end, ${kind.name}, $enclosing)';
}

/// The union of some spans, for asking quickly whether a position is inside
/// any of them.
class Coverage {
  Coverage(Iterable<Token> spans) {
    final sorted = spans.toList()..sort((a, b) => a.start.compareTo(b.start));
    for (final span in sorted) {
      if (_ends.isNotEmpty && span.start <= _ends.last) {
        if (span.end > _ends.last) _ends.last = span.end;
      } else {
        _starts.add(span.start);
        _ends.add(span.end);
      }
    }
  }

  final _starts = <int>[];
  final _ends = <int>[];

  bool covers(int position) {
    // The last merged span starting at or before position.
    var low = 0;
    var high = _starts.length;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      if (_starts[middle] <= position) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    final index = low - 1;
    return index >= 0 && position < _ends[index];
  }
}

/// The spans first, then every other token with the spans it sits inside.
List<StyledRange> styledRanges(List<Token> tokens) {
  final spans = [
    for (final token in tokens)
      if (spanKinds.contains(token.kind)) token,
  ];
  final coverage = {
    for (final kind in spanKinds) kind: Coverage(spans.where((span) => span.kind == kind)),
  };
  return [
    for (final span in spans) StyledRange(span.start, span.end, span.kind),
    for (final token in tokens)
      if (!spanKinds.contains(token.kind))
        StyledRange(token.start, token.end, token.kind, {
          for (final kind in spanKinds)
            if (coverage[kind]!.covers(token.start)) kind,
        }),
  ];
}
