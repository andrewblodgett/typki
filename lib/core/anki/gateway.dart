/// What Typki needs from Anki, as an interface: AnkiConnect implements it for
/// real, and tests run it against the fake in fake_anki.dart.
library;

class AnkiError implements Exception {
  const AnkiError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Anki is closed, or AnkiConnect is not installed.
class AnkiUnavailableError extends AnkiError {
  const AnkiUnavailableError(super.message);
}

class DuplicateNoteError extends AnkiError {
  const DuplicateNoteError(super.message);
}

/// Something answered at the AnkiConnect address, but not AnkiConnect.
class NotAnkiConnectError extends AnkiError {
  const NotAnkiConnectError(super.message);
}

class AnkiConnectTooOldError extends AnkiError {
  const AnkiConnectTooOldError(super.message);
}

final class NewNote {
  const NewNote({
    required this.deckName,
    required this.modelName,
    required this.fields,
    required this.tags,
  });

  final String deckName;
  final String modelName;
  final Map<String, String> fields;
  final List<String> tags;
}

final class NoteRecord {
  const NoteRecord({
    required this.noteId,
    required this.modelName,
    required this.tags,
    required this.fields,
    required this.cardIds,
    required this.modified,
    required this.deckName,
  });

  final int noteId;
  final String modelName;
  final List<String> tags;
  final Map<String, String> fields;
  final List<int> cardIds;

  /// When the note last changed, in seconds since the epoch.
  final int modified;

  /// The deck of the note's first card.
  final String deckName;
}

/// A note type's card templates, by template name, then by side
/// (`Front` and `Back`).
typedef CardTemplates = Map<String, Map<String, String>>;

abstract interface class AnkiGateway {
  Future<int> version();
  Future<List<String>> deckNames();
  Future<void> createDeck(String deckName);
  Future<List<String>> modelNames();
  Future<List<String>> modelFieldNames(String modelName);
  Future<CardTemplates> modelTemplates(String modelName);
  Future<String> modelStyling(String modelName);
  Future<void> createModel(
    String modelName, {
    required List<String> fieldNames,
    required String css,
    required List<Map<String, String>> templates,
  });
  Future<void> addModelField(String modelName, String fieldName);
  Future<void> updateModelTemplates(String modelName, CardTemplates templates);
  Future<void> updateModelStyling(String modelName, String css);
  Future<List<String>> getTags();
  Future<int> addNote(NewNote note);
  Future<void> updateNoteFields(int noteId, Map<String, String> fields);

  /// Updates many notes in one request. The result has, for each update in
  /// order, null when it worked or Anki's error.
  Future<List<String?>> updateManyNoteFields(List<(int, Map<String, String>)> updates);
  Future<void> updateNoteTags(int noteId, List<String> tags);
  Future<void> changeDeck(List<int> cardIds, String deckName);
  Future<List<int>> findNotes(String query);
  Future<List<NoteRecord>> notesInfo(List<int> noteIds);
  Future<void> deleteNotes(List<int> noteIds);
}
