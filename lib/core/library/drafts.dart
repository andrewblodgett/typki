/// Drafts on disk: the card being written, and folders of whole cards such as
/// the outbox of cards waiting for Anki.
///
/// The JSON keys are the Python app's, so drafts and queued cards it left
/// behind open in this one.
library;

import 'dart:convert';
import 'dart:io';

import '../domain/card.dart';
import 'files.dart';

/// The one card being written in Capture, kept between runs.
class DraftStore {
  const DraftStore(this.file);

  final File file;

  void save(CardDraft draft) => writeDraft(file, draft);

  CardDraft? load() => readDraft(file);
}

/// A folder holding one file per card, named by its source id, so saving a
/// card again replaces its earlier version.
class DraftFolder {
  const DraftFolder(this.directory);

  final Directory directory;

  File fileFor(String sourceId) => File('${directory.path}/$sourceId.json');

  void put(CardDraft draft) => writeDraft(fileFor(draft.sourceId), draft);

  void remove(String sourceId) {
    final file = fileFor(sourceId);
    if (file.existsSync()) file.deleteSync();
  }

  List<File> files() => directory.existsSync()
      ? [
          for (final entity in directory.listSync())
            if (entity is File && entity.path.endsWith('.json')) entity,
        ]
      : [];

  /// The cards, oldest change first; unreadable files are skipped.
  List<CardDraft> drafts() {
    final byAge = files()..sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
    return [for (final file in byAge) ?readDraft(file)];
  }

  int count() => files().length;
}

Map<String, Object?> draftToJson(CardDraft draft) => {
  'deck_name': draft.deckName,
  'template_name': draft.templateName,
  'tags': draft.tags,
  'front': draft.front,
  'back': draft.back,
  'source_id': draft.sourceId,
  'note_id': draft.noteId,
};

CardDraft draftFromJson(Map<String, Object?> data) {
  final noteId = data['note_id'];
  return CardDraft(
    deckName: data['deck_name']! as String,
    templateName: (data['template_name'] ?? '') as String,
    tags: [for (final tag in (data['tags'] ?? <Object?>[]) as List<Object?>) tag! as String],
    front: (data['front'] ?? '') as String,
    back: (data['back'] ?? '') as String,
    sourceId: data['source_id']! as String,
    noteId: noteId == null ? null : (noteId as num).toInt(),
  );
}

void writeDraft(File file, CardDraft draft) =>
    writeTextAtomically(file, const JsonEncoder.withIndent('  ').convert(draftToJson(draft)));

/// The draft in [file], or null when it is missing or not a draft.
CardDraft? readDraft(File file) {
  try {
    return draftFromJson(jsonDecode(file.readAsStringSync()) as Map<String, Object?>);
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  } on TypeError {
    return null;
  }
}
