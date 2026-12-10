/// The real [AnkiGateway]: JSON over HTTP to the AnkiConnect add-on.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'gateway.dart';

const defaultAnkiUrl = 'http://127.0.0.1:8765';
const apiVersion = 6;

/// Pauses before the second and third tries when Anki refused the connection,
/// which it does for a moment while starting up.
const retryDelays = [Duration(milliseconds: 150), Duration(milliseconds: 400)];
const _duplicateMarker = 'duplicate';
const _cardsInfoChunk = 500;

/// The errno Linux gives a refused connection.
const _connectionRefused = 111;

class AnkiConnectGateway implements AnkiGateway {
  AnkiConnectGateway({this.url = defaultAnkiUrl, this.timeout = const Duration(seconds: 10)});

  final String url;
  final Duration timeout;

  Future<Object?> invoke(String action, [Map<String, Object?> params = const {}]) async {
    final body = await _sendWithRetries(
      jsonEncode({'action': action, 'version': apiVersion, 'params': params}),
    );
    final Object? reply;
    try {
      reply = jsonDecode(body);
    } on FormatException {
      throw NotAnkiConnectError('$url is not AnkiConnect');
    }
    if (reply is! Map<String, Object?> || !reply.containsKey('result')) {
      throw NotAnkiConnectError('$url is not AnkiConnect');
    }
    final error = reply['error'];
    if (error != null) {
      if ('$error'.contains(_duplicateMarker)) throw DuplicateNoteError('$error');
      throw AnkiError('$action: $error');
    }
    return reply['result'];
  }

  Future<String> _sendWithRetries(String payload) async {
    Object? lastError;
    for (final delay in [Duration.zero, ...retryDelays]) {
      if (delay > Duration.zero) await Future<void>.delayed(delay);
      try {
        return await _send(payload);
      } on Exception catch (error) {
        lastError = error;
        // Only a refused connection certainly never reached Anki, so only then
        // is sending again safe (an addNote sent twice adds two notes).
        if (!wasNeverSent(error)) break;
      }
    }
    throw AnkiUnavailableError('AnkiConnect is not reachable at $url: $lastError');
  }

  Future<String> _send(String payload) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.postUrl(Uri.parse(url));
      final body = utf8.encode(payload);
      // AnkiConnect reads exactly Content-Length bytes. Without the length,
      // Dart sends the body chunked, AnkiConnect sees an empty request and
      // answers with its plain-text greeting instead of JSON.
      request.headers.contentType = ContentType.json;
      request.contentLength = body.length;
      request.add(body);
      final response = await request.close().timeout(timeout);
      return await response.transform(utf8.decoder).join().timeout(timeout);
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<int> version() async => (await invoke('version'))! as int;

  @override
  Future<List<String>> deckNames() async => _strings(await invoke('deckNames'));

  @override
  Future<void> createDeck(String deckName) => invoke('createDeck', {'deck': deckName});

  @override
  Future<List<String>> modelNames() async => _strings(await invoke('modelNames'));

  @override
  Future<List<String>> modelFieldNames(String modelName) async =>
      _strings(await invoke('modelFieldNames', {'modelName': modelName}));

  @override
  Future<CardTemplates> modelTemplates(String modelName) async {
    final templates = (await invoke('modelTemplates', {'modelName': modelName}))! as Map;
    return {
      for (final MapEntry(:key, :value) in templates.entries)
        key as String: {
          for (final side in (value as Map).entries) side.key as String: '${side.value}',
        },
    };
  }

  @override
  Future<String> modelStyling(String modelName) async {
    final styling = (await invoke('modelStyling', {'modelName': modelName}))! as Map;
    return (styling['css'] ?? '') as String;
  }

  @override
  Future<void> createModel(
    String modelName, {
    required List<String> fieldNames,
    required String css,
    required List<Map<String, String>> templates,
  }) => invoke('createModel', {
    'modelName': modelName,
    'inOrderFields': fieldNames,
    'css': css,
    'isCloze': false,
    'cardTemplates': templates,
  });

  @override
  Future<void> addModelField(String modelName, String fieldName) =>
      invoke('modelFieldAdd', {'modelName': modelName, 'fieldName': fieldName});

  @override
  Future<void> updateModelTemplates(String modelName, CardTemplates templates) =>
      invoke('updateModelTemplates', {
        'model': {'name': modelName, 'templates': templates},
      });

  @override
  Future<void> updateModelStyling(String modelName, String css) => invoke('updateModelStyling', {
    'model': {'name': modelName, 'css': css},
  });

  @override
  Future<List<String>> getTags() async => _strings(await invoke('getTags'));

  @override
  Future<int> addNote(NewNote note) async =>
      (await invoke('addNote', {
            'note': {
              'deckName': note.deckName,
              'modelName': note.modelName,
              'fields': note.fields,
              'tags': note.tags,
            },
          }))!
          as int;

  @override
  Future<void> updateNoteFields(int noteId, Map<String, String> fields) =>
      invoke('updateNoteFields', {
        'note': {'id': noteId, 'fields': fields},
      });

  @override
  Future<List<String?>> updateManyNoteFields(List<(int, Map<String, String>)> updates) async {
    if (updates.isEmpty) return [];
    final actions = [
      for (final (noteId, fields) in updates)
        {
          'action': 'updateNoteFields',
          'version': apiVersion,
          'params': {
            'note': {'id': noteId, 'fields': fields},
          },
        },
    ];
    final results = (await invoke('multi', {'actions': actions}))! as List;
    return [
      for (final result in results)
        result is Map && result['error'] != null ? '${result['error']}' : null,
    ];
  }

  @override
  Future<void> updateNoteTags(int noteId, List<String> tags) =>
      invoke('updateNoteTags', {'note': noteId, 'tags': tags});

  @override
  Future<void> changeDeck(List<int> cardIds, String deckName) =>
      invoke('changeDeck', {'cards': cardIds, 'deck': deckName});

  @override
  Future<List<int>> findNotes(String query) async => [
    for (final noteId in (await invoke('findNotes', {'query': query}))! as List) noteId as int,
  ];

  @override
  Future<List<NoteRecord>> notesInfo(List<int> noteIds) async {
    if (noteIds.isEmpty) return [];
    final rawNotes = [
      for (final note in (await invoke('notesInfo', {'notes': noteIds}))! as List)
        if (note is Map<String, Object?> && note.isNotEmpty) note,
    ];
    final firstCardIds = [
      for (final note in rawNotes)
        if (note['cards'] case [final int first, ...]) first,
    ];
    final deckByCard = await _deckNamesByCard(firstCardIds);
    return [for (final note in rawNotes) toNoteRecord(note, deckByCard)];
  }

  Future<Map<int, String>> _deckNamesByCard(List<int> cardIds) async {
    final deckByCard = <int, String>{};
    for (var start = 0; start < cardIds.length; start += _cardsInfoChunk) {
      final end = start + _cardsInfoChunk < cardIds.length
          ? start + _cardsInfoChunk
          : cardIds.length;
      final cards = (await invoke('cardsInfo', {'cards': cardIds.sublist(start, end)}))! as List;
      for (final card in cards.cast<Map<String, Object?>>()) {
        deckByCard[card['cardId']! as int] = card['deckName']! as String;
      }
    }
    return deckByCard;
  }

  @override
  Future<void> deleteNotes(List<int> noteIds) => invoke('deleteNotes', {'notes': noteIds});
}

/// Whether [error] means the request certainly never reached Anki.
bool wasNeverSent(Exception error) =>
    error is SocketException && error.osError?.errorCode == _connectionRefused;

List<String> _strings(Object? result) => [for (final item in result! as List) item as String];

NoteRecord toNoteRecord(Map<String, Object?> rawNote, Map<int, String> deckByCard) {
  final cardIds = [
    for (final cardId in (rawNote['cards'] ?? const <Object?>[]) as List) cardId as int,
  ];
  final fields = rawNote['fields']! as Map<String, Object?>;
  return NoteRecord(
    noteId: rawNote['noteId']! as int,
    modelName: rawNote['modelName']! as String,
    tags: [for (final tag in (rawNote['tags'] ?? const <Object?>[]) as List) tag as String],
    fields: {
      for (final MapEntry(:key, :value) in fields.entries) key: '${(value! as Map)['value']}',
    },
    cardIds: cardIds,
    modified: (rawNote['mod'] ?? 0) as int,
    deckName: cardIds.isEmpty ? '' : deckByCard[cardIds.first] ?? '',
  );
}
