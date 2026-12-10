/// What the Browse page shows: Typki's cards in Anki, newest first, a page
/// at a time, filtered by an Anki search as you type.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../core/anki/gateway.dart';
import '../core/card_service.dart';
import 'background.dart';

const searchDelay = Duration(milliseconds: 250);
const browsePageSize = 40;
const ankiUnreachableSummary = 'Anki is not running';

String summaryText(int total, String query) {
  if (total == 0) return query.isEmpty ? 'No cards yet' : 'No cards match';
  return total == 1 ? '1 card' : '$total cards';
}

class BrowseSession extends ChangeNotifier {
  BrowseSession(this.service) {
    _searchTimer = Debouncer(searchDelay, search);
    var lastQuery = query.text;
    query.addListener(() {
      if (query.text == lastQuery) return;
      lastQuery = query.text;
      _searchTimer.start();
    });
  }

  final CardService service;
  final query = TextEditingController();
  final searchFocus = FocusNode(debugLabel: 'search');
  final cardsFocus = FocusNode(debugLabel: 'cards');

  /// Anki stopped answering.
  void Function()? onAnkiUnreachable;
  void Function(Object error)? onError;

  List<CardSummary> cards = const [];
  int total = 0;
  int? selected;
  String summary = '';
  bool loading = false;
  int _generation = 0;
  late final Debouncer _searchTimer;

  String get _query => query.text.trim();

  int? get selectedNoteId => selected == null ? null : cards[selected!].card.noteId;

  void focusSearch() {
    searchFocus.requestFocus();
    query.selection = TextSelection(baseOffset: 0, extentOffset: query.text.length);
  }

  Future<void> search() {
    _searchTimer.stop();
    _generation++;
    return _requestPage(offset: 0, limit: browsePageSize);
  }

  /// Loads again what is shown, keeping the selected card selected.
  Future<void> reload() {
    _searchTimer.stop();
    _generation++;
    return _requestPage(
      offset: 0,
      limit: math.max(cards.length, browsePageSize),
      keepNoteId: selectedNoteId,
    );
  }

  Future<void> loadMore() async {
    if (loading || cards.length >= total) return;
    await _requestPage(offset: cards.length, limit: browsePageSize);
  }

  Future<void> _requestPage({required int offset, required int limit, int? keepNoteId}) async {
    loading = true;
    final generation = _generation;
    final asked = _query;
    try {
      final result = await service.search(asked, offset: offset, limit: limit);
      if (generation != _generation) return;
      total = result.total;
      summary = summaryText(total, asked);
      if (offset == 0) {
        cards = result.cards;
        if (cards.isEmpty) {
          selected = null;
        } else {
          final kept = cards.indexWhere((summary) => summary.card.noteId == keepNoteId);
          selected = kept < 0 ? 0 : kept;
        }
      } else {
        cards = [...cards, ...result.cards];
      }
    } on AnkiUnavailableError {
      if (generation != _generation) return;
      summary = ankiUnreachableSummary;
      onAnkiUnreachable?.call();
    } catch (error) {
      if (generation != _generation) return;
      onError?.call(error);
    } finally {
      if (generation == _generation) loading = false;
    }
    notifyListeners();
  }

  void select(int? index) {
    selected = index;
    notifyListeners();
  }

  void removeNote(int noteId) {
    final index = cards.indexWhere((summary) => summary.card.noteId == noteId);
    if (index < 0) return;
    cards = [...cards]..removeAt(index);
    total--;
    summary = summaryText(total, _query);
    if (cards.isEmpty) {
      selected = null;
    } else if (selected != null) {
      selected = math.min(selected!, cards.length - 1);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _searchTimer.stop();
    // Drops the answer to any search still on its way.
    _generation++;
    query.dispose();
    searchFocus.dispose();
    cardsFocus.dispose();
    super.dispose();
  }
}
