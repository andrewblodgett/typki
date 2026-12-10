/// A card as an agent or a script asks for it, from flags or from JSON.
library;

import 'dart:convert';

import '../core/domain/card.dart';

/// The keys a JSON card may have. Unknown keys are refused, so a typo such as
/// `"deck_name"` is caught instead of silently dropped.
const cardJsonKeys = {'front', 'back', 'deck', 'tags', 'template'};

final class CardRequest {
  CardRequest({
    required this.front,
    required this.back,
    this.deck,
    List<String> tags = const [],
    this.template,
  }) : tags = List.unmodifiable(tags);

  final String front;
  final String back;
  final String? deck;
  final List<String> tags;

  /// The header function the card is written with, like `Theorem`. It adds
  /// its tag, so the app knows the template when the card is opened.
  final String? template;
}

/// The cards in [text]: one JSON object, or a list of them. Throws a
/// [FormatException] that says which card is wrong and why.
List<CardRequest> parseCardRequests(String text) {
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException catch (error) {
    throw FormatException('The input is not valid JSON: ${error.message}');
  }
  final items = decoded is List ? decoded : [decoded];
  if (items.isEmpty) throw const FormatException('The JSON list has no cards.');
  return [
    for (var index = 0; index < items.length; index++) _cardFromJson(items[index], index + 1),
  ];
}

CardRequest _cardFromJson(Object? item, int number) {
  final where = 'Card $number';
  if (item is! Map<String, Object?>) {
    throw FormatException('$where is not a JSON object.');
  }
  final unknown = item.keys.where((key) => !cardJsonKeys.contains(key)).toList();
  if (unknown.isNotEmpty) {
    throw FormatException(
      '$where has unknown keys ${unknown.join(', ')}; '
      'the keys are ${cardJsonKeys.join(', ')}.',
    );
  }
  String? text(String key, {bool required = false}) {
    final value = item[key];
    if (value == null && !required) return null;
    if (value is! String) throw FormatException('$where needs "$key" as a string.');
    return value;
  }

  return CardRequest(
    front: text('front', required: true)!,
    back: text('back', required: true)!,
    deck: text('deck'),
    tags: _tagsFromJson(item['tags'], where),
    template: text('template'),
  );
}

List<String> _tagsFromJson(Object? tags, String where) => switch (tags) {
  null => const [],
  String() => parseTags(tags),
  List() when tags.every((tag) => tag is String) => parseTags(tags.join(' ')),
  _ => throw FormatException('$where needs "tags" as a list of strings.'),
};
