/// Cards: a draft being written, and a card as Anki stores it.
library;

import 'dart:math';

import 'template.dart';

final _random = Random.secure();

/// A random (version 4) UUID, which ties a card's sources to its note.
String newSourceId() {
  final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  return [
    hex.substring(0, 8),
    hex.substring(8, 12),
    hex.substring(12, 16),
    hex.substring(16, 20),
    hex.substring(20),
  ].join('-');
}

class CardDraft {
  CardDraft({
    required this.deckName,
    required this.templateName,
    required List<String> tags,
    required this.front,
    required this.back,
    String? sourceId,
    this.noteId,
  }) : tags = List.unmodifiable(tags),
       sourceId = sourceId ?? newSourceId();

  final String deckName;
  final String templateName;
  final List<String> tags;
  final String front;
  final String back;
  final String sourceId;

  /// The Anki note this draft edits, or null for a new card.
  final int? noteId;
}

class StoredCard {
  StoredCard({
    required this.noteId,
    required this.deckName,
    required List<String> tags,
    required this.frontSource,
    required this.backSource,
    required this.sourceId,
    required this.preambleHash,
    required this.rendererVersion,
    required this.frontSvg,
    required this.backSvg,
    required List<int> cardIds,
    required this.modified,
  }) : tags = List.unmodifiable(tags),
       cardIds = List.unmodifiable(cardIds);

  final int noteId;
  final String deckName;
  final List<String> tags;
  final String frontSource;
  final String backSource;
  final String sourceId;
  final String preambleHash;
  final String rendererVersion;
  final String frontSvg;
  final String backSvg;
  final List<int> cardIds;
  final int modified;

  CardDraft asDraft({String templateName = ''}) => CardDraft(
    deckName: deckName,
    templateName: templateName,
    tags: tags,
    front: frontSource,
    back: backSource,
    sourceId: sourceId.isEmpty ? null : sourceId,
    noteId: noteId,
  );
}

/// Why a card cannot be saved yet, or null when it can.
String? missingContent(String front, String back) {
  if (front.trim().isEmpty) return 'The front is empty';
  if (back.trim().isEmpty) return 'The back is empty';
  if (placeholderPattern.hasMatch(front) || placeholderPattern.hasMatch(back)) {
    return 'Fill in the «» placeholders';
  }
  return null;
}

/// The tags in [text], split on whitespace, each kept once in first-seen order.
List<String> parseTags(String text) =>
    List.unmodifiable(text.split(RegExp(r'\s+')).where((tag) => tag.isNotEmpty).toSet());
