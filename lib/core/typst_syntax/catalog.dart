/// What Typst itself defines (functions, symbols and their variants), asked of
/// the Typst CLI once, for completion.
library;

import 'dart:convert';

import '../render/typst_cli.dart';

const catalogModules = ['std', 'math', 'sym', 'calc'];

/// Typst code that describes every name in [catalogModules].
final catalogExpression =
    '''{
let describe(module) = dictionary(module).pairs().map(((name, value)) => {
  let kind = str(type(value))
  (
    name: name,
    kind: kind,
    glyph: if kind == "symbol" { str(value) } else { none },
    variants: if kind == "symbol" { repr(value) } else { none },
  )
})
(${catalogModules.map((name) => '$name: describe($name)').join(', ')})
}''';

final _variantPattern = RegExp(r'\(\s*"([^"]*)",\s*"((?:[^"\\]|\\.)*)"\s*\)');
final _unicodeEscape = RegExp(r'\\u\{([0-9a-fA-F]+)\}');
const callableKinds = {'function', 'type'};

final class Entry {
  const Entry(this.name, this.kind, {this.glyph = '', this.variants = const []});

  final String name;

  /// Typst's name for the value's type: `function`, `symbol`, `module`, ...
  final String kind;

  /// For a symbol, the character it shows.
  final String glyph;

  /// For a symbol, its modifier chains and their characters, like
  /// `('r.double', '⇒')` for `arrow`.
  final List<(String, String)> variants;

  bool get callable => callableKinds.contains(kind);
}

final class Catalog {
  const Catalog([this.modules = const {}]);

  final Map<String, Map<String, Entry>> modules;

  Map<String, Entry> module(String name) => modules[name] ?? const {};
}

String decodeGlyph(String raw) => raw
    .replaceAllMapped(
      _unicodeEscape,
      (match) => String.fromCharCode(int.parse(match.group(1)!, radix: 16)),
    )
    .replaceAll(r'\"', '"');

/// The variants in a symbol's `repr`, which lists them as `("r", "→")`.
List<(String, String)> parseVariants(String? representation) {
  if (representation == null || representation.isEmpty) return const [];
  return [
    for (final match in _variantPattern.allMatches(representation))
      if (match.group(1)!.isNotEmpty) (match.group(1)!, decodeGlyph(match.group(2)!)),
  ];
}

Catalog parseCatalog(String payload) {
  final data = jsonDecode(payload) as Map<String, Object?>;
  return Catalog({
    for (final MapEntry(key: moduleName, value: entries) in data.entries)
      moduleName: {
        for (final entry in (entries! as List<Object?>).cast<Map<String, Object?>>())
          entry['name']! as String: Entry(
            entry['name']! as String,
            entry['kind']! as String,
            glyph: (entry['glyph'] as String?) ?? '',
            variants: parseVariants(entry['variants'] as String?),
          ),
      },
  });
}

/// Asks [typst] for its catalog; an empty one when it cannot say, so
/// completion still offers keywords and the header's own definitions.
Future<Catalog> queryCatalog(TypstCli typst) async {
  final payload = await typst.evalJson(catalogExpression);
  if (payload == null) return const Catalog();
  try {
    return parseCatalog(payload);
  } on FormatException {
    return const Catalog();
  } on TypeError {
    return const Catalog();
  }
}
