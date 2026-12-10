/// An in-memory Anki that speaks AnkiConnect, for tests and `--fake-anki`. It
/// implements only the actions Typki uses, with Anki's behavior where Typki
/// depends on it: duplicate fronts are refused, decks nest with `::`, and
/// searches understand the terms Typki builds.
library;

import 'dart:convert';
import 'dart:io';

const defaultDeck = 'Default';
final _htmlTag = RegExp('<[^>]+>');

String stripHtml(String value) => value.replaceAll(_htmlTag, '').trim();

/// An action Anki refuses; AnkiConnect reports it as the reply's error.
class FakeAnkiError implements Exception {
  const FakeAnkiError(this.message);

  final String message;

  @override
  String toString() => message;
}

class FakeModel {
  FakeModel(this.name, this.fields, this.css, this.templates);

  final String name;
  final List<String> fields;
  String css;
  final Map<String, Map<String, String>> templates;
}

class FakeNote {
  FakeNote({
    required this.noteId,
    required this.modelName,
    required this.fields,
    required this.tags,
    required this.cardId,
    required this.deckName,
    required this.modified,
  });

  final int noteId;
  final String modelName;
  final Map<String, String> fields;
  List<String> tags;
  final int cardId;
  String deckName;
  int modified;

  /// Stands for the card's review history, which an edit must keep.
  int reviewCount = 0;
}

class FakeAnki {
  final decks = <String>{defaultDeck};
  final models = <String, FakeModel>{};
  final notes = <int, FakeNote>{};
  var _nextId = 1700000000000;

  int _newId() => _nextId++;

  int _now() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

  /// Runs [action], throwing [FakeAnkiError] where Anki would report an error.
  Object? handle(String action, Map<String, Object?> params) {
    Object? param(String name) => params[name];
    return switch (action) {
      'version' => 6,
      'deckNames' => decks.toList()..sort(),
      'createDeck' => createDeck(param('deck')! as String),
      'modelNames' => models.keys.toList()..sort(),
      'createModel' => _createModel(params),
      'modelFieldNames' => List.of(requireModel(param('modelName')! as String).fields),
      'modelTemplates' => requireModel(param('modelName')! as String).templates,
      'modelStyling' => {'css': requireModel(param('modelName')! as String).css},
      'modelFieldAdd' => _modelFieldAdd(
        param('modelName')! as String,
        param('fieldName')! as String,
      ),
      'updateModelTemplates' => _updateModelTemplates(param('model')! as Map<String, Object?>),
      'updateModelStyling' => _updateModelStyling(param('model')! as Map<String, Object?>),
      'getTags' => ({for (final note in notes.values) ...note.tags}.toList()..sort()),
      'addNote' => _addNote(param('note')! as Map<String, Object?>),
      'updateNoteFields' => _updateNoteFields(param('note')! as Map<String, Object?>),
      'updateNoteTags' => _updateNoteTags(param('note')! as int, param('tags')! as List),
      'changeDeck' => _changeDeck(param('cards')! as List, param('deck')! as String),
      'deleteNotes' => _deleteNotes(param('notes')! as List),
      'findNotes' => findNotes(param('query')! as String),
      'notesInfo' => _notesInfo(param('notes')! as List),
      'cardsInfo' => _cardsInfo(param('cards')! as List),
      'multi' => _multi(param('actions')! as List),
      _ => throw FakeAnkiError('unsupported action $action'),
    };
  }

  int createDeck(String deck) {
    final parts = deck.split('::');
    for (var length = 1; length <= parts.length; length++) {
      decks.add(parts.take(length).join('::'));
    }
    return deck.hashCode.abs();
  }

  Map<String, Object?> _createModel(Map<String, Object?> params) {
    final name = params['modelName']! as String;
    if (models.containsKey(name)) throw const FakeAnkiError('Model name already exists');
    final cardTemplates = (params['cardTemplates']! as List).cast<Map<String, Object?>>();
    models[name] = FakeModel(
      name,
      [for (final field in params['inOrderFields']! as List) field as String],
      params['css']! as String,
      {
        for (final (index, template) in cardTemplates.indexed)
          (template['Name'] ?? 'Card ${index + 1}') as String: {
            'Front': template['Front']! as String,
            'Back': template['Back']! as String,
          },
      },
    );
    return {'name': name};
  }

  Null _modelFieldAdd(String modelName, String fieldName) {
    requireModel(modelName).fields.add(fieldName);
    for (final note in notes.values) {
      if (note.modelName == modelName) note.fields.putIfAbsent(fieldName, () => '');
    }
    return null;
  }

  Null _updateModelTemplates(Map<String, Object?> model) {
    final templates = model['templates']! as Map<String, Object?>;
    requireModel(model['name']! as String).templates.addAll({
      for (final MapEntry(:key, :value) in templates.entries)
        key: {
          for (final side in (value! as Map<String, Object?>).entries)
            side.key: side.value! as String,
        },
    });
    return null;
  }

  Null _updateModelStyling(Map<String, Object?> model) {
    requireModel(model['name']! as String).css = model['css']! as String;
    return null;
  }

  int _addNote(Map<String, Object?> note) {
    final model = requireModel(note['modelName']! as String);
    final deckName = note['deckName']! as String;
    if (!decks.contains(deckName)) throw const FakeAnkiError('deck was not found');
    final given = note['fields']! as Map<String, Object?>;
    final fields = {for (final name in model.fields) name: '${given[name] ?? ''}'};
    final firstField = stripHtml(fields[model.fields.first]!);
    if (firstField.isEmpty) throw const FakeAnkiError('cannot create note because it is empty');
    for (final existing in notes.values) {
      if (existing.modelName == model.name &&
          stripHtml(existing.fields[model.fields.first]!) == firstField) {
        throw const FakeAnkiError('cannot create note because it is a duplicate');
      }
    }
    final noteId = _newId();
    notes[noteId] = FakeNote(
      noteId: noteId,
      modelName: model.name,
      fields: fields,
      tags: [for (final tag in (note['tags'] ?? const <Object?>[]) as List) tag as String],
      cardId: _newId(),
      deckName: deckName,
      modified: _now(),
    );
    return noteId;
  }

  Null _updateNoteFields(Map<String, Object?> note) {
    final stored = requireNote(note['id']! as int);
    for (final MapEntry(:key, :value) in (note['fields']! as Map<String, Object?>).entries) {
      if (stored.fields.containsKey(key)) stored.fields[key] = value! as String;
    }
    stored.modified = _now();
    return null;
  }

  Null _updateNoteTags(int noteId, List<Object?> tags) {
    requireNote(noteId).tags = [for (final tag in tags) tag! as String];
    return null;
  }

  Null _changeDeck(List<Object?> cards, String deck) {
    createDeck(deck);
    for (final stored in notes.values) {
      if (cards.contains(stored.cardId)) stored.deckName = deck;
    }
    return null;
  }

  Null _deleteNotes(List<Object?> noteIds) {
    for (final noteId in noteIds) {
      notes.remove(noteId);
    }
    return null;
  }

  List<int> findNotes(String query) {
    final search = parseSearch(splitSearchWords(query));
    return [
      for (final note in notes.values)
        if (search.matches(this, note)) note.noteId,
    ]..sort();
  }

  List<Map<String, Object?>> _notesInfo(List<Object?> noteIds) => [
    for (final noteId in noteIds)
      if (notes[noteId] case final stored?)
        {
          'noteId': stored.noteId,
          'modelName': stored.modelName,
          'tags': List.of(stored.tags),
          'fields': {
            for (final (index, name) in requireModel(stored.modelName).fields.indexed)
              name: {'value': stored.fields[name] ?? '', 'order': index},
          },
          'cards': [stored.cardId],
          'mod': stored.modified,
        }
      else
        <String, Object?>{},
  ];

  List<Map<String, Object?>> _cardsInfo(List<Object?> cardIds) {
    final byCard = {for (final note in notes.values) note.cardId: note};
    return [
      for (final cardId in cardIds)
        if (byCard[cardId] case final note?)
          {'cardId': cardId, 'note': note.noteId, 'deckName': note.deckName},
    ];
  }

  List<Object?> _multi(List<Object?> actions) => [
    for (final entry in actions.cast<Map<String, Object?>>()) _multiEntry(entry),
  ];

  Object? _multiEntry(Map<String, Object?> entry) {
    try {
      final result = handle(
        entry['action']! as String,
        (entry['params'] ?? const <String, Object?>{}) as Map<String, Object?>,
      );
      return entry.containsKey('version') ? {'result': result, 'error': null} : result;
    } on FakeAnkiError catch (error) {
      return {'result': null, 'error': error.message};
    }
  }

  bool matchesTerm(FakeNote note, String term) {
    if (term.startsWith('-')) return !matchesTerm(note, term.substring(1));
    final colon = term.indexOf(':');
    if (colon < 0) {
      final needle = term.toLowerCase();
      return note.fields.values.any((text) => stripHtml(text).toLowerCase().contains(needle));
    }
    final key = term.substring(0, colon).toLowerCase();
    final value = term.substring(colon + 1);
    switch (key) {
      case 'note':
        return note.modelName == value;
      case 'deck':
        return deckAndAncestors(note.deckName).any((deck) => searchPatternMatches(value, deck));
      case 'tag':
        return note.tags.contains(value);
      case 'nid':
        return value.split(',').contains('${note.noteId}');
    }
    for (final MapEntry(key: name, value: text) in note.fields.entries) {
      if (name.toLowerCase() == key) return searchPatternMatches(value, text);
    }
    return false;
  }

  FakeModel requireModel(String name) =>
      models[name] ?? (throw FakeAnkiError('model was not found: $name'));

  FakeNote requireNote(int noteId) =>
      notes[noteId] ?? (throw FakeAnkiError('note was not found: $noteId'));
}

sealed class SearchPart {
  bool matches(FakeAnki anki, FakeNote note);
}

final class SearchTerm implements SearchPart {
  const SearchTerm(this.text);

  final String text;

  @override
  bool matches(FakeAnki anki, FakeNote note) => anki.matchesTerm(note, text);
}

/// Terms joined by `or` into alternatives; each alternative needs all of its
/// parts to match.
final class SearchGroup implements SearchPart {
  const SearchGroup(this.alternatives);

  final List<List<SearchPart>> alternatives;

  @override
  bool matches(FakeAnki anki, FakeNote note) =>
      alternatives.any((parts) => parts.every((part) => part.matches(anki, note)));
}

/// Splits a search the way Anki reads it, and the way Python's shlex split it
/// for the Python fake: on whitespace, with `(` and `)` as words of their own,
/// double or single quotes grouping a word, and a backslash escaping the next
/// character (inside double quotes only a quote or a backslash).
List<String> splitSearchWords(String query) {
  final words = <String>[];
  final word = StringBuffer();
  var inWord = false;
  void finishWord() {
    if (inWord) words.add(word.toString());
    word.clear();
    inWord = false;
  }

  var index = 0;
  while (index < query.length) {
    final character = query[index];
    if (character.trim().isEmpty) {
      finishWord();
      index += 1;
    } else if (character == '(' || character == ')') {
      finishWord();
      words.add(character);
      index += 1;
    } else if (character == '"' || character == "'") {
      inWord = true;
      index += 1;
      while (index < query.length && query[index] != character) {
        final escapes =
            character == '"' &&
            query[index] == r'\' &&
            index + 1 < query.length &&
            (query[index + 1] == '"' || query[index + 1] == r'\');
        if (escapes) index += 1;
        word.write(query[index]);
        index += 1;
      }
      if (index >= query.length) throw const FakeAnkiError('No closing quotation');
      index += 1;
    } else if (character == r'\') {
      if (index + 1 >= query.length) throw const FakeAnkiError('No escaped character');
      word.write(query[index + 1]);
      inWord = true;
      index += 2;
    } else {
      word.write(character);
      inWord = true;
      index += 1;
    }
  }
  finishWord();
  return words;
}

SearchGroup parseSearch(List<String> words) {
  final (group, rest) = _parseSearchGroup(words);
  if (rest.isNotEmpty) throw const FakeAnkiError('unbalanced parentheses in search');
  return group;
}

(SearchGroup, List<String>) _parseSearchGroup(List<String> words) {
  final alternatives = <List<SearchPart>>[[]];
  var rest = words;
  while (rest.isNotEmpty && rest.first != ')') {
    final word = rest.first;
    rest = rest.sublist(1);
    if (word == '(') {
      final (inner, afterInner) = _parseSearchGroup(rest);
      if (afterInner.isEmpty) throw const FakeAnkiError('unbalanced parentheses in search');
      alternatives.last.add(inner);
      rest = afterInner.sublist(1);
    } else if (word.toLowerCase() == 'or') {
      alternatives.add([]);
    } else {
      alternatives.last.add(SearchTerm(word));
    }
  }
  return (SearchGroup(alternatives), rest);
}

/// `A::B::C`, then `A::B`, then `A`: a deck search matches subdecks.
List<String> deckAndAncestors(String deckName) {
  final parts = deckName.split('::');
  return [for (var length = parts.length; length > 0; length--) parts.take(length).join('::')];
}

/// Anki's search wildcards: `*` for any run of characters, `_` for one, and a
/// backslash for a literal one.
bool searchPatternMatches(String pattern, String text) {
  final regex = StringBuffer('^');
  var index = 0;
  while (index < pattern.length) {
    final character = pattern[index];
    if (character == r'\' && index + 1 < pattern.length) {
      regex.write(RegExp.escape(pattern[index + 1]));
      index += 2;
      continue;
    }
    regex.write(switch (character) {
      '*' => '.*',
      '_' => '.',
      _ => RegExp.escape(character),
    });
    index += 1;
  }
  regex.write(r'$');
  return RegExp(regex.toString(), caseSensitive: false, dotAll: true).hasMatch(text);
}

/// What AnkiConnect answers a request it could not read, as plain text.
const ankiConnectGreeting = 'AnkiConnect v.6';

/// A [FakeAnki] served over HTTP on a free local port.
class FakeAnkiConnect {
  FakeAnkiConnect._(this.anki, this._server);

  static Future<FakeAnkiConnect> start([FakeAnki? anki]) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final fake = FakeAnkiConnect._(anki ?? FakeAnki(), server);
    server.listen(fake._respond);
    return fake;
  }

  final FakeAnki anki;
  final HttpServer _server;

  String get url => 'http://127.0.0.1:${_server.port}';

  Future<void> _respond(HttpRequest request) async {
    final text = await utf8.decoder.bind(request).join();
    // Like the real add-on, read only a body whose length was given: a chunked
    // one counts as no request at all, answered with the greeting.
    if (request.contentLength < 0 || text.isEmpty) {
      request.response.write(ankiConnectGreeting);
      await request.response.close();
      return;
    }
    final payload = jsonDecode(text) as Map<String, Object?>;
    Map<String, Object?> reply;
    try {
      final result = anki.handle(
        payload['action']! as String,
        (payload['params'] ?? const <String, Object?>{}) as Map<String, Object?>,
      );
      reply = {'result': result, 'error': null};
    } on FakeAnkiError catch (error) {
      reply = {'result': null, 'error': error.message};
    }
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode(reply));
    await request.response.close();
  }

  Future<void> close() => _server.close(force: true);
}
