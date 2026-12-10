/// Re-rendering cards whose header or renderer changed since they were saved.
library;

import 'anki/note_type.dart' as note_type;
import 'anki/search.dart';
import 'card_service.dart';
import 'domain/preamble.dart';
import 'render/diagnostics.dart';
import 'render/plain_text.dart';

/// Cards re-rendered and written per request to Anki, and the step at which
/// progress is reported and a cancel is noticed.
const chunkSize = 25;
const _titleLength = 80;

final class StalenessReport {
  const StalenessReport({required this.staleNoteIds, required this.total});

  final List<int> staleNoteIds;
  final int total;

  int get staleCount => staleNoteIds.length;
}

final class RerenderFailure {
  const RerenderFailure({
    required this.noteId,
    required this.deckName,
    required this.title,
    required this.reason,
    this.diagnostics = const [],
  });

  final int noteId;
  final String deckName;

  /// The start of the card's front, as plain text, to recognize it by.
  final String title;
  final String reason;
  final List<Diagnostic> diagnostics;
}

final class RerenderProgress {
  const RerenderProgress({required this.done, required this.total});

  final int done;
  final int total;

  @override
  bool operator ==(Object other) =>
      other is RerenderProgress && other.done == done && other.total == total;

  @override
  int get hashCode => Object.hash(done, total);

  @override
  String toString() => 'RerenderProgress($done/$total)';
}

class RerenderReport {
  final compiled = <int>[];
  final updated = <int>[];
  final failures = <RerenderFailure>[];
  var cancelled = false;
}

/// Typki's notes whose stored header hash and renderer are both current.
String freshNotesQuery(String typeQuery, String preambleHash, String rendererVersion) =>
    '$typeQuery '
    '${quotedTerm(note_type.preambleHashField, preambleHash)} '
    '${quotedTerm(note_type.rendererVersionField, rendererVersion)}';

List<List<int>> chunked(List<int> items, int size) => [
  for (var start = 0; start < items.length; start += size)
    items.sublist(start, start + size < items.length ? start + size : items.length),
];

class Rerenderer {
  const Rerenderer(this.service);

  final CardService service;

  /// Which of Typki's notes are stale: all of them, less those Anki finds
  /// with the current header hash and renderer.
  Future<StalenessReport> staleness() async {
    final gateway = service.gateway;
    final typeQuery = noteTypeQuery();
    final noteIds = await gateway.findNotes(typeQuery);
    if (noteIds.isEmpty) return const StalenessReport(staleNoteIds: [], total: 0);
    final preambleHash = service.library.preamble().hash;
    final fresh = (await gateway.findNotes(
      freshNotesQuery(typeQuery, preambleHash, service.renderer.rendererVersion),
    )).toSet();
    return StalenessReport(
      staleNoteIds: noteIds.where((noteId) => !fresh.contains(noteId)).toList()..sort(),
      total: noteIds.length,
    );
  }

  /// Re-renders [noteIds] with the current header. Only with [apply] are the
  /// results written to Anki; a card that fails to compile is never written.
  /// [isCancelled] is checked between chunks.
  Future<RerenderReport> run(
    List<int> noteIds, {
    required bool apply,
    void Function(RerenderProgress progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final report = RerenderReport();
    final preamble = service.library.preamble();
    var processed = 0;
    for (final chunk in chunked(noteIds, chunkSize)) {
      if (isCancelled?.call() ?? false) {
        report.cancelled = true;
        break;
      }
      await service.exclusively(() => _processChunk(chunk, preamble, apply, report));
      processed += chunk.length;
      onProgress?.call(RerenderProgress(done: processed, total: noteIds.length));
    }
    return report;
  }

  Future<void> _processChunk(
    List<int> chunk,
    Preamble preamble,
    bool apply,
    RerenderReport report,
  ) async {
    final updates = <(int, Map<String, String>)>[];
    for (final record in await service.gateway.notesInfo(chunk)) {
      if (record.modelName != note_type.noteTypeName) continue;
      final card = toStoredCard(record);
      final cardRender = await service.renderWith(preamble, card.frontSource, card.backSource);
      if (!cardRender.ok) {
        final plain = plainTextFromSource(card.frontSource);
        report.failures.add(
          RerenderFailure(
            noteId: card.noteId,
            deckName: card.deckName,
            title: plain.isEmpty
                ? 'Note ${card.noteId}'
                : plain.substring(0, plain.length < _titleLength ? plain.length : _titleLength),
            reason: 'compile error',
            diagnostics: [...cardRender.front.errors, ...cardRender.back.errors],
          ),
        );
        continue;
      }
      report.compiled.add(card.noteId);
      updates.add((card.noteId, service.renderedFields(card.asDraft(), cardRender)));
    }
    if (!apply || updates.isEmpty) return;
    final errors = await service.gateway.updateManyNoteFields(updates);
    for (var index = 0; index < updates.length; index++) {
      final (noteId, _) = updates[index];
      final error = errors[index];
      if (error == null) {
        report.updated.add(noteId);
      } else {
        report.failures.add(
          RerenderFailure(noteId: noteId, deckName: '', title: 'Note $noteId', reason: error),
        );
      }
    }
  }
}
