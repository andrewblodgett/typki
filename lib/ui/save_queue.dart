/// Cards waiting to be saved to Anki, saved one at a time in the background.
///
/// Every card goes into the outbox folder before it is sent and comes out once
/// Anki has it, so a card is never lost: not when Anki is closed, and not when
/// the app is closed or crashes mid-save. The next time Anki answers, the
/// outbox is sent.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/anki/gateway.dart';
import '../core/card_service.dart';
import '../core/domain/card.dart';
import '../core/library/drafts.dart';

const savedStatus = 'Saved';
const queuedStatus = 'Queued until Anki is open';
const notSavedStatus = 'Not saved';

class SaveQueue extends ChangeNotifier {
  SaveQueue(this.service, this.outbox);

  final CardService service;
  final DraftFolder outbox;

  /// A card Anki took.
  void Function(CardDraft draft, SaveResult result)? onSaved;

  /// A card Anki refused, or that failed to compile. It is out of the outbox.
  void Function(CardDraft draft)? onRejected;

  /// Anki stopped answering; the cards wait in the outbox.
  void Function()? onWentOffline;

  final _pending = <CardDraft>[];
  bool _closed = false;
  CardDraft? _inFlight;
  bool _offline = false;
  final _statusBySource = <String, String>{};

  bool get idle => _inFlight == null && _pending.isEmpty;

  String? statusOf(String sourceId) => _statusBySource[sourceId];

  bool isSaving(String sourceId) =>
      _inFlight?.sourceId == sourceId || _pending.any((draft) => draft.sourceId == sourceId);

  int get queuedCount => outbox.count();

  void enqueue(CardDraft draft) {
    outbox.put(draft);
    if (_offline) {
      _statusBySource[draft.sourceId] = queuedStatus;
      notifyListeners();
      return;
    }
    _pending
      ..removeWhere((queued) => queued.sourceId == draft.sourceId)
      ..add(draft);
    notifyListeners();
    _process();
  }

  /// Anki answers again: send what waits in the outbox.
  void goOnline() {
    _offline = false;
    for (final draft in outbox.drafts()) {
      if (!isSaving(draft.sourceId)) _pending.add(draft);
    }
    notifyListeners();
    _process();
  }

  Future<void> _process() async {
    if (_closed || _inFlight != null || _pending.isEmpty) return;
    final draft = _inFlight = _pending.removeAt(0);
    try {
      final result = await service.save(draft);
      if (_closed) return;
      _inFlight = null;
      _finish(draft);
      _statusBySource[draft.sourceId] = savedStatus;
      onSaved?.call(draft, result);
    } on AnkiUnavailableError {
      if (_closed) return;
      _inFlight = null;
      _offline = true;
      for (final waiting in [draft, ..._pending]) {
        _statusBySource[waiting.sourceId] = queuedStatus;
      }
      _pending.clear();
      onWentOffline?.call();
      notifyListeners();
      return;
    } catch (error) {
      if (_closed) return;
      _inFlight = null;
      _finish(draft);
      _statusBySource[draft.sourceId] = switch (error) {
        RenderFailedError() => '$notSavedStatus: compile error',
        DuplicateNoteError() => '$notSavedStatus: duplicate front',
        _ => '$notSavedStatus: $error',
      };
      onRejected?.call(draft);
    }
    notifyListeners();
    unawaited(_process());
  }

  /// Stops sending. A card still waiting stays in the outbox for next time.
  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }

  /// Takes [draft] out of the outbox, unless a newer version of the same
  /// card is still waiting to be sent.
  void _finish(CardDraft draft) {
    if (!isSaving(draft.sourceId)) outbox.remove(draft.sourceId);
  }
}
