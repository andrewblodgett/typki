/// Completion for the editor: what can follow `#` or appear in math, from the
/// header's own definitions, Typst's keywords and Typst's catalog.
library;

import '../domain/template.dart';
import 'catalog.dart';
import 'lexer.dart';

final _codePathCharacter = RegExp('[A-Za-z0-9_.-]');
final _mathPathCharacter = RegExp('[A-Za-z0-9.]');
final _pathStart = RegExp(r'^[\p{L}_]', unicode: true);

/// In math, completion opens by itself only after this many letters, since
/// single letters are mostly variables.
const mathAutoPrefixLength = 2;
const maximumItems = 80;
const valueKeywords = {'none', 'auto', 'true', 'false'};
const literalKinds = {Kind.string, Kind.comment, Kind.raw};

final class Completion {
  const Completion(this.label, this.insert, this.detail, this.kind, this.cursorOffset);

  /// What the list shows and the typed prefix matches against.
  final String label;

  /// What is inserted in place of the prefix.
  final String insert;

  /// Shown beside the label: a symbol's glyph, a function's parameters, ...
  final String detail;

  /// `function`, `variable`, `symbol`, `module` or `keyword`.
  final String kind;

  /// Where the cursor goes, counted from the start of [insert].
  final int cursorOffset;

  factory Completion.plain(String label, String detail, String kind) =>
      Completion(label, label, detail, kind, label.length);
}

final class CompletionResult {
  const CompletionResult(this.replaceStart, this.replaceEnd, this.prefix, this.items);

  final int replaceStart;
  final int replaceEnd;
  final String prefix;
  final List<Completion> items;
}

List<Completion> headerDefinitions(String header) {
  final definitions = <String, Completion>{};
  for (final match in letDefinition.allMatches(header)) {
    final name = match.group(2)!;
    final parameters = match.group(3);
    if (parameters == null) {
      definitions.putIfAbsent(name, () => Completion.plain(name, 'header', 'variable'));
    } else {
      final names = parameters
          .split(',')
          .map((part) => part.trim())
          .where((part) => part.isNotEmpty);
      definitions.putIfAbsent(
        name,
        () => Completion(name, name, '(${names.join(', ')})', 'function', name.length),
      );
    }
  }
  return List.unmodifiable(definitions.values);
}

Completion entryCompletion(Entry entry) {
  if (entry.kind == 'symbol') return Completion.plain(entry.name, entry.glyph, 'symbol');
  if (entry.callable) {
    return Completion(entry.name, entry.name, entry.kind, 'function', entry.name.length);
  }
  return Completion.plain(entry.name, entry.kind, entry.kind == 'module' ? 'module' : 'variable');
}

/// Keywords, statement keywords followed by a space. Right after `#` only
/// statements and values make sense.
List<Completion> keywordCompletions({required bool statementsOnly}) => [
  for (final keyword in keywords.toList()..sort())
    if (statementKeywords.contains(keyword))
      Completion(keyword, '$keyword ', 'keyword', 'keyword', keyword.length + 1)
    else if (valueKeywords.contains(keyword) || !statementsOnly)
      Completion.plain(keyword, 'keyword', 'keyword'),
];

/// A function gets `()` with the cursor inside, unless arguments already follow.
Completion withCallParentheses(Completion completion, String nextCharacter) {
  if (completion.kind != 'function' || nextCharacter == '(' || nextCharacter == '[') {
    return completion;
  }
  return Completion(
    completion.label,
    '${completion.insert}()',
    completion.detail,
    completion.kind,
    completion.insert.length + 1,
  );
}

/// How well [label] matches [prefix]: 0 starts with it, 1 does ignoring case,
/// 2 contains it; null for no match.
int? matchTier(String label, String prefix) {
  if (prefix.isEmpty || label.startsWith(prefix)) return 0;
  final lowerLabel = label.toLowerCase();
  final lowerPrefix = prefix.toLowerCase();
  if (lowerLabel.startsWith(lowerPrefix)) return 1;
  if (prefix.length >= 2 && lowerLabel.contains(lowerPrefix)) return 2;
  return null;
}

/// The matching candidates, best first: by match tier, then [preferred]
/// labels, then shorter, then alphabetical. Each label appears once.
List<Completion> ranked(
  Iterable<Completion> candidates,
  String prefix, {
  Set<String> preferred = const {},
}) {
  final seen = <String>{};
  final scored = <(int, int, Completion)>[];
  for (final candidate in candidates) {
    if (seen.contains(candidate.label)) continue;
    final tier = matchTier(candidate.label, prefix);
    if (tier == null) continue;
    seen.add(candidate.label);
    scored.add((tier, preferred.contains(candidate.label) ? 0 : 1, candidate));
  }
  scored.sort((a, b) {
    for (final order in [
      a.$1.compareTo(b.$1),
      a.$2.compareTo(b.$2),
      a.$3.label.length.compareTo(b.$3.label.length),
      a.$3.label.compareTo(b.$3.label),
    ]) {
      if (order != 0) return order;
    }
    return 0;
  });
  return [for (final (_, _, completion) in scored.take(maximumItems)) completion];
}

/// True when [prefix] is already a whole label and no longer one starts with it.
bool isAlreadyComplete(List<Completion> items, String prefix) =>
    items.any((item) => item.label == prefix) &&
    !items.any((item) => item.label != prefix && item.label.startsWith(prefix));

int pathStart(String text, int position, RegExp allowed) {
  var start = position;
  while (start > 0 && allowed.hasMatch(text[start - 1])) {
    start -= 1;
  }
  return start;
}

List<Completion> variantCompletions(Entry entry, String typed) => ranked([
  for (final (modifiers, glyph) in entry.variants)
    if (modifiers.startsWith(typed)) Completion.plain(modifiers, glyph, 'symbol'),
], typed);

CompletionResult? memberCompletions(
  Catalog catalog,
  Map<String, Entry> scope,
  List<String> segments,
  int position,
  String nextCharacter,
) {
  final first = segments.first;
  final Entry? entry;
  final List<String> modifierSegments;
  if (catalogModules.contains(first) && first != 'std') {
    final module = catalog.module(first);
    if (segments.length == 2) {
      final prefix = segments[1];
      final items = [
        for (final item in ranked(module.values.map(entryCompletion), prefix))
          withCallParentheses(item, nextCharacter),
      ];
      return CompletionResult(position - prefix.length, position, prefix, items);
    }
    entry = module[segments[1]];
    modifierSegments = segments.sublist(2);
  } else {
    entry = scope[first];
    modifierSegments = segments.sublist(1);
  }
  if (entry == null || entry.variants.isEmpty) return null;
  final typed = modifierSegments.join('.');
  return CompletionResult(
    position - typed.length,
    position,
    typed,
    variantCompletions(entry, typed),
  );
}

bool literalIsClosed(String text, Token token) {
  final content = text.substring(token.start, token.end);
  return switch (token.kind) {
    Kind.string => content.length >= 2 && content.endsWith('"'),
    Kind.raw => content.length >= 2 && content.endsWith('`'),
    _ => content.length >= 4 && content.startsWith('/*') && content.endsWith('*/'),
  };
}

/// Whether [position] is inside a string, comment or raw block, where nothing
/// should complete.
bool insideLiteral(String text, Lexed lexed, int position) {
  for (final token in lexed.tokens) {
    if (!literalKinds.contains(token.kind) || !(token.start < position && position <= token.end)) {
      continue;
    }
    if (position < token.end || !literalIsClosed(text, token)) return true;
  }
  return false;
}

/// What could complete the word before [position], or null when nothing
/// should be offered. Without [explicit] (the user asking for completion),
/// completion stays quiet where it would mostly get in the way.
CompletionResult? complete(
  String text,
  int position,
  Catalog catalog, {
  String header = '',
  bool explicit = false,
}) {
  final lexed = lex(text);
  if (insideLiteral(text, lexed, position)) return null;
  final mode = lexed.modeAt(position);
  final codeStart = pathStart(text, position, _codePathCharacter);
  final afterHash = codeStart > 0 && text[codeStart - 1] == '#';
  final Mode scopeMode;
  final int start;
  if (afterHash || mode == Mode.code) {
    scopeMode = Mode.code;
    start = codeStart;
  } else if (mode == Mode.math) {
    scopeMode = Mode.math;
    start = pathStart(text, position, _mathPathCharacter);
  } else {
    return null;
  }
  final path = text.substring(start, position);
  if (path.isNotEmpty && !_pathStart.hasMatch(path)) return null;
  final segments = path.split('.');
  final scope = scopeMode == Mode.math
      ? {...catalog.module('sym'), ...catalog.module('math')}
      : catalog.module('std');
  final nextCharacter = position < text.length ? text[position] : '';
  if (segments.length > 1) {
    return memberCompletions(catalog, scope, segments, position, nextCharacter);
  }
  final prefix = segments.first;
  if (!explicit) {
    if (scopeMode == Mode.math && prefix.length < mathAutoPrefixLength) return null;
    if (scopeMode == Mode.code && prefix.isEmpty && !afterHash) return null;
  }
  final definitions = headerDefinitions(header);
  final candidates = [
    ...definitions,
    if (scopeMode == Mode.code) ...keywordCompletions(statementsOnly: afterHash),
    ...scope.values.map(entryCompletion),
  ];
  final items = [
    for (final item in ranked(
      candidates,
      prefix,
      preferred: {for (final definition in definitions) definition.label},
    ))
      withCallParentheses(item, nextCharacter),
  ];
  if (!explicit && isAlreadyComplete(items, prefix)) return null;
  return CompletionResult(start, position, prefix, items);
}
