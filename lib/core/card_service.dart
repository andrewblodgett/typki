/// Cards in Anki: rendering and saving them, opening and finding them, and
/// keeping the "Typki Card" note type in shape. The app and the `typki`
/// command both go through here.
library;

import 'anki/gateway.dart';
import 'anki/note_type.dart' as note_type;
import 'anki/search.dart';
import 'domain/card.dart';
import 'domain/preamble.dart';
import 'domain/staleness.dart' as staleness;
import 'library/store.dart';
import 'render/compiler.dart';
import 'serial_queue.dart';

const defaultSearchLimit = 40;
const minimumAnkiConnectVersion = 6;
const updateNotAppliedMessage =
    "Anki did not apply the update. If this note is open in Anki's Browse window "
    'or editor, close it there and save again.';

final class CardRender {
  const CardRender({
    required this.front,
    required this.back,
    required this.preambleHash,
    required this.rendererVersion,
  });

  final SideRender front;
  final SideRender back;
  final String preambleHash;
  final String rendererVersion;

  bool get ok => front.ok && back.ok;
}

class RenderFailedError implements Exception {
  const RenderFailedError(this.cardRender);

  final CardRender cardRender;

  @override
  String toString() => 'The card has compile errors, so nothing was saved.';
}

class NotTypkiNoteError extends AnkiError {
  const NotTypkiNoteError(super.message);
}

class NoteMissingError extends AnkiError {
  const NoteMissingError(super.message);
}

final class SaveResult {
  const SaveResult({required this.noteId, required this.created});

  final int noteId;
  final bool created;
}

final class CardSummary {
  const CardSummary({required this.card, required this.stale});

  final StoredCard card;
  final bool stale;
}

final class SearchResult {
  const SearchResult({required this.cards, required this.total});

  final List<CardSummary> cards;
  final int total;
}

String noteTypeQuery() => quotedTerm('note', note_type.noteTypeName);

/// Typki's notes matching [userQuery]. The parentheses keep `a or b` from
/// also matching other note types that contain b.
String typkiNotesMatching(String userQuery) =>
    userQuery.trim().isEmpty ? noteTypeQuery() : '${noteTypeQuery()} ($userQuery)';

StoredCard toStoredCard(NoteRecord record) {
  String field(String name) => record.fields[name] ?? '';
  return StoredCard(
    noteId: record.noteId,
    deckName: record.deckName,
    tags: record.tags,
    frontSource: field(note_type.frontSourceField),
    backSource: field(note_type.backSourceField),
    sourceId: field(note_type.sourceIdField),
    preambleHash: field(note_type.preambleHashField),
    rendererVersion: field(note_type.rendererVersionField),
    frontSvg: field(note_type.frontField),
    backSvg: field(note_type.backField),
    cardIds: record.cardIds,
    modified: record.modified,
  );
}

class CardService {
  CardService(this.gateway, this.library, this.renderer);

  final AnkiGateway gateway;
  final Library library;
  final Renderer renderer;

  /// Saves and deletes run one at a time, so two saves of the same new card
  /// cannot both find no note and both add one.
  final _writes = SerialQueue();

  /// Checks that AnkiConnect is new enough, and makes or repairs the note
  /// type, as the app does when it connects. Throws [AnkiUnavailableError]
  /// when Anki is closed.
  Future<void> prepareAnki() async {
    if (await gateway.version() < minimumAnkiConnectVersion) {
      throw const AnkiConnectTooOldError(
        'AnkiConnect is out of date. Update it in Anki under Tools, Add-ons.',
      );
    }
    final health = await checkNoteType();
    if (!health.healthy) await repairNoteType(health);
  }

  Future<note_type.NoteTypeHealth> checkNoteType() async {
    final modelNames = await gateway.modelNames();
    if (!modelNames.contains(note_type.noteTypeName)) {
      return const note_type.NoteTypeHealth(exists: false);
    }
    return note_type.diagnoseNoteType(
      modelNames: modelNames,
      modelFieldNames: await gateway.modelFieldNames(note_type.noteTypeName),
      templates: await gateway.modelTemplates(note_type.noteTypeName),
      styling: await gateway.modelStyling(note_type.noteTypeName),
    );
  }

  Future<void> createNoteType() => gateway.createModel(
    note_type.noteTypeName,
    fieldNames: note_type.fieldNames,
    css: note_type.cardCss,
    templates: [
      {'Name': note_type.cardTemplateName, ...note_type.cardTemplate},
    ],
  );

  Future<void> repairNoteType(note_type.NoteTypeHealth health) async {
    if (!health.exists) return createNoteType();
    for (final fieldName in health.missingFields) {
      await gateway.addModelField(note_type.noteTypeName, fieldName);
    }
    if (health.templatesDiffer) {
      await gateway.updateModelTemplates(note_type.noteTypeName, {
        note_type.cardTemplateName: note_type.cardTemplate,
      });
    }
    if (health.stylingDiffers) {
      await gateway.updateModelStyling(note_type.noteTypeName, note_type.cardCss);
    }
  }

  Future<CardRender> render(String frontSource, String backSource) =>
      renderWith(library.preamble(), frontSource, backSource);

  Future<CardRender> renderWith(Preamble preamble, String frontSource, String backSource) async {
    final (front, back) = await (
      renderer.renderSide(frontSource, preamble),
      renderer.renderSide(backSource, preamble),
    ).wait;
    return CardRender(
      front: front,
      back: back,
      preambleHash: preamble.hash,
      rendererVersion: renderer.rendererVersion,
    );
  }

  bool isStale(StoredCard card, Preamble preamble) => staleness.isStale(
    storedPreambleHash: card.preambleHash,
    storedRendererVersion: card.rendererVersion,
    currentPreambleHash: preamble.hash,
    currentRendererVersion: renderer.rendererVersion,
  );

  /// Renders [draft] and saves it: as a new note, or over the note it came
  /// from (found by note id, else by source id). Throws [RenderFailedError],
  /// saving nothing, when a side does not compile.
  Future<SaveResult> save(CardDraft draft) => _writes.run(() => _save(draft));

  Future<SaveResult> _save(CardDraft draft) async {
    final cardRender = await render(draft.front, draft.back);
    if (!cardRender.ok) throw RenderFailedError(cardRender);
    final fields = renderedFields(draft, cardRender);
    final record = await existingRecord(draft);
    if (record != null) {
      await updateExisting(record, draft, fields);
      return SaveResult(noteId: record.noteId, created: false);
    }
    await gateway.createDeck(draft.deckName);
    final noteId = await gateway.addNote(
      NewNote(
        deckName: draft.deckName,
        modelName: note_type.noteTypeName,
        fields: fields,
        tags: draft.tags,
      ),
    );
    return SaveResult(noteId: noteId, created: true);
  }

  Map<String, String> renderedFields(CardDraft draft, CardRender cardRender) => {
    note_type.frontField: cardRender.front.svg!,
    note_type.backField: cardRender.back.svg!,
    note_type.frontSourceField: draft.front,
    note_type.backSourceField: draft.back,
    note_type.sourceIdField: draft.sourceId,
    note_type.preambleHashField: cardRender.preambleHash,
    note_type.rendererVersionField: cardRender.rendererVersion,
  };

  Future<int?> findBySourceId(String sourceId) async {
    final matches = await gateway.findNotes(
      '${noteTypeQuery()} ${quotedTerm(note_type.sourceIdField, sourceId)}',
    );
    return matches.isEmpty ? null : matches.first;
  }

  Future<NoteRecord?> existingRecord(CardDraft draft) async {
    final noteId = draft.noteId;
    if (noteId != null) {
      try {
        return await requireTypkiRecord(noteId);
      } on NoteMissingError {
        // Deleted in Anki since it was opened, so it is saved as a new note.
      }
    }
    final found = await findBySourceId(draft.sourceId);
    return found == null ? null : requireTypkiRecord(found);
  }

  Future<void> updateExisting(
    NoteRecord record,
    CardDraft draft,
    Map<String, String> renderedFields,
  ) async {
    final noteId = record.noteId;
    final storedSourceId = record.fields[note_type.sourceIdField] ?? '';
    final fields = storedSourceId.isEmpty
        ? renderedFields
        : {...renderedFields, note_type.sourceIdField: storedSourceId};
    await gateway.updateNoteFields(noteId, fields);
    if (!_sameTags(record.tags, draft.tags)) await gateway.updateNoteTags(noteId, draft.tags);
    if (record.deckName != draft.deckName && record.cardIds.isNotEmpty) {
      await gateway.changeDeck(record.cardIds, draft.deckName);
    }
    final updated = await requireTypkiRecord(noteId);
    if (updated.fields[note_type.frontSourceField] != fields[note_type.frontSourceField] ||
        updated.fields[note_type.frontField] != fields[note_type.frontField]) {
      throw const AnkiError(updateNotAppliedMessage);
    }
  }

  Future<NoteRecord> requireTypkiRecord(int noteId) async {
    final records = await gateway.notesInfo([noteId]);
    if (records.isEmpty) throw NoteMissingError('Note $noteId no longer exists in Anki.');
    final record = records.first;
    if (record.modelName != note_type.noteTypeName) {
      throw NotTypkiNoteError('Note $noteId was not created by Typki and is read-only.');
    }
    return record;
  }

  Future<StoredCard> open(int noteId) async => toStoredCard(await requireTypkiRecord(noteId));

  Future<void> delete(int noteId) => _writes.run(() => gateway.deleteNotes([noteId]));

  /// Runs [work] with no save or delete running alongside it, for other code
  /// that writes notes (re-rendering a deck).
  Future<T> exclusively<T>(Future<T> Function() work) => _writes.run(work);

  /// Typki's cards matching [query], newest first, [limit] of them from
  /// [offset], with the total that match.
  Future<SearchResult> search(
    String query, {
    int offset = 0,
    int limit = defaultSearchLimit,
  }) async {
    final noteIds = (await gateway.findNotes(typkiNotesMatching(query)))
      ..sort((a, b) => b.compareTo(a));
    final page = noteIds.skip(offset).take(limit).toList();
    final records = await gateway.notesInfo(page);
    final preamble = library.preamble();
    return SearchResult(
      cards: [
        for (final card in records.map(toStoredCard))
          CardSummary(card: card, stale: isStale(card, preamble)),
      ],
      total: noteIds.length,
    );
  }
}

bool _sameTags(List<String> a, List<String> b) =>
    a.toSet().containsAll(b) && b.toSet().containsAll(a);
