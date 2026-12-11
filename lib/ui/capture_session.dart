/// What the Capture page is doing: the card being written, its preview and
/// errors, and when it is saved.
///
/// A card saves itself: once it compiles and has both sides, a pause in
/// typing sends it to the save queue. Leaving a card (a new card, opening
/// another) saves it first, after one last render, unless it has a problem
/// worth showing, like an unfilled «placeholder».
///
/// A card an agent drafted is the exception. It opens for review and never
/// saves itself: "Save" sends it, "Discard" drops it, and until either it
/// stays in the review folder with your edits.
library;

import 'package:flutter/widgets.dart';

import '../core/card_service.dart';
import '../core/domain/card.dart';
import '../core/domain/template.dart';
import '../core/library/drafts.dart';
import '../core/library/store.dart';
import '../core/typst_syntax/catalog.dart';
import 'background.dart';
import 'editor/editor_field.dart';
import 'editor/typst_controller.dart';
import 'preview.dart';
import 'save_queue.dart';
import 'themes.dart';

const renderDelay = Duration(milliseconds: 60);
const autosaveDelay = Duration(milliseconds: 400);
const draftSaveDelay = Duration(milliseconds: 400);
const defaultDeck = 'Default';
const savingStatus = 'Saving…';
const reviewStatus = 'Drafted by an agent';

/// What decides whether a card changed since it was saved.
typedef Snapshot = (String deck, String tags, String front, String back);

Snapshot snapshotOf(CardDraft draft) =>
    (draft.deckName, draft.tags.join(' '), draft.front, draft.back);

class CaptureSession extends ChangeNotifier {
  CaptureSession({
    required this.service,
    required this.saveQueue,
    required this.draftStore,
    required this.reviewFolder,
    required this.catalog,
    required TypkiTheme theme,
  }) : front = TypstController(theme: theme),
       back = TypstController(theme: theme) {
    headerText = _readHeader();
    templates = templatesFromHeader(headerText);
    _onTextChange(front, _onSourceChanged);
    _onTextChange(back, _onSourceChanged);
    _onTextChange(deck, _onMetadataChanged);
    _onTextChange(tags, _onMetadataChanged);
    _render = Coalescer(_renderJob, onDone: _onRendered, onError: _onRenderCrashed);
    _renderTimer = Debouncer(renderDelay, requestRender);
    _autosaveTimer = Debouncer(autosaveDelay, _autosave);
    _draftTimer = Debouncer(draftSaveDelay, saveDraft);
    deck.text = defaultDeck;
  }

  final CardService service;
  final SaveQueue saveQueue;
  final DraftStore draftStore;

  /// Cards agents drafted, waiting for review.
  final DraftFolder reviewFolder;
  final Catalog Function() catalog;

  final TypstController front;
  final TypstController back;
  final deck = TextEditingController();
  final tags = TextEditingController();
  final frontFocus = FocusNode(debugLabel: 'front');
  final backFocus = FocusNode(debugLabel: 'back');
  final deckFocus = FocusNode(debugLabel: 'deck');
  final tagsFocus = FocusNode(debugLabel: 'tags');

  /// The template button, which Ctrl+T opens.
  final templateButtonKey = GlobalKey();

  /// Called when a reviewed card is saved or discarded, to show the next.
  void Function()? onReviewDone;

  late String headerText;
  late List<Template> templates;
  String templateName = '';
  String sourceId = newSourceId();
  int? noteId;

  /// Whether the card shown came from an agent and waits for review.
  bool reviewing = false;

  SideImage frontImage = const SideImage();
  SideImage backImage = const SideImage();
  FieldMessage frontMessage = const FieldMessage();
  FieldMessage backMessage = const FieldMessage();
  bool phone = false;
  List<String> deckNames = const [defaultDeck];
  List<String> knownTags = const [];

  Snapshot? _savedSnapshot;
  (String, String)? _renderingSources;
  bool _lastRenderOk = false;

  /// Whether the last render of this card compiled.
  bool get lastRenderOk => _lastRenderOk;
  void Function()? _leaveAction;

  /// Called if the card waiting to be left turns out not to compile.
  void Function()? _onLeaveRefused;
  bool _restoring = false;
  late final Coalescer<CardRender> _render;
  late final Debouncer _renderTimer;
  late final Debouncer _autosaveTimer;
  late final Debouncer _draftTimer;

  set theme(TypkiTheme theme) {
    front.theme = theme;
    back.theme = theme;
  }

  void _onTextChange(TextEditingController controller, void Function() onChange) {
    var last = controller.text;
    controller.addListener(() {
      if (controller.text == last) return;
      last = controller.text;
      onChange();
    });
  }

  String _readHeader() {
    try {
      return service.library.readHeader();
    } on HeaderMissingError {
      return '';
    }
  }

  void refreshTemplates() {
    headerText = _readHeader();
    templates = templatesFromHeader(headerText);
    notifyListeners();
  }

  Template get template => findTemplate(templateName, templates);

  String get deckName => deck.text.trim().isEmpty ? defaultDeck : deck.text.trim();

  CardDraft currentDraft() => CardDraft(
    deckName: deckName,
    templateName: templateName,
    tags: parseTags(tags.text),
    front: front.text,
    back: back.text,
    sourceId: sourceId,
    noteId: noteId,
  );

  Snapshot get _snapshot => snapshotOf(currentDraft());

  bool get isSavable =>
      missingContent(front.text, back.text) == null && _snapshot != _savedSnapshot;

  bool get _mayAutosave => isSavable && !reviewing;

  String get saveStatus {
    if (_autosaveTimer.isActive || saveQueue.isSaving(sourceId)) return savingStatus;
    if (reviewing) return reviewStatus;
    return saveQueue.statusOf(sourceId) ?? '';
  }

  bool get saveStatusIsError => saveStatus.startsWith(notSavedStatus);

  /// Whether the card may be left as it is. A half-written card says what it
  /// lacks and keeps the focus; an untouched or empty one may go.
  bool canLeaveCard() {
    final (frontText, backText) = (front.text, back.text);
    final missing = missingContent(frontText, backText);
    if (missing == null ||
        (frontText.trim().isEmpty && backText.trim().isEmpty) ||
        _snapshot == _savedSnapshot) {
      return true;
    }
    final onFront =
        frontText.trim().isEmpty ||
        (backText.trim().isNotEmpty && placeholderPattern.hasMatch(frontText));
    final (controller, focus) = onFront ? (front, frontFocus) : (back, backFocus);
    if (frontText.trim().isNotEmpty && backText.trim().isNotEmpty) {
      controller.selectPlaceholder(forward: true, from: 0);
    }
    if (onFront) {
      frontMessage = FieldMessage.problem(missing);
    } else {
      backMessage = FieldMessage.problem(missing);
    }
    focus.requestFocus();
    notifyListeners();
    return false;
  }

  void _showDraft(CardDraft draft, {required bool saved, bool review = false}) {
    _leaveAction = null;
    _onLeaveRefused = null;
    _restoring = true;
    try {
      deck.text = draft.deckName;
      templateName = findTemplate(draft.templateName, templates).name;
      tags.text = draft.tags.join(' ');
      back.text = draft.back;
      front.setSource(draft.front);
      sourceId = draft.sourceId;
      noteId = draft.noteId;
      reviewing = review;
    } finally {
      _restoring = false;
    }
    _savedSnapshot = saved ? _snapshot : null;
    frontMessage = backMessage = const FieldMessage();
    frontFocus.requestFocus();
    requestRender();
    saveDraft();
    notifyListeners();
  }

  /// Shows the card left from last time, or a new one.
  void restore(CardDraft? draft) {
    if (draft == null) return _startNewCard(blank.name);
    final review = reviewFolder.fileFor(draft.sourceId).existsSync();
    _showDraft(draft, saved: false, review: review);
  }

  /// "Save & new": saves this card and starts another with the same
  /// template. For a card under review, this is how it gets saved.
  void newCard() {
    if (reviewing) return approveReview();
    _leaveCardThen(() => _startNewCard(templateName));
  }

  void approveReview() => _leaveCardThen(() {
    final draft = currentDraft();
    _savedSnapshot = snapshotOf(draft);
    reviewFolder.remove(draft.sourceId);
    reviewing = false;
    saveQueue.enqueue(draft);
    notifyListeners();
    onReviewDone?.call();
  });

  void discardReview() {
    _autosaveTimer.stop();
    reviewFolder.remove(sourceId);
    reviewing = false;
    onReviewDone?.call();
  }

  void chooseTemplate(String name) {
    _autosaveTimer.stop();
    _startNewCard(name);
  }

  void startBlankCard() => _startNewCard(blank.name);

  void _startNewCard(String name) {
    final chosen = findTemplate(name, templates);
    final retagged = retagForTemplate(parseTags(tags.text), chosen, templates);
    _showDraft(
      CardDraft(
        deckName: deckName,
        templateName: chosen.name,
        tags: retagged,
        front: chosen.front,
        back: '',
      ),
      saved: true,
    );
  }

  void loadCard(StoredCard card) {
    final draft = card.asDraft(templateName: templateForTags(card.tags, templates).name);
    _leaveCardThen(() => _showDraft(draft, saved: true));
  }

  /// Shows a card that was not saved, like one Anki refused, so it saves
  /// once it can.
  void reopenUnsaved(CardDraft draft, {void Function()? onShown}) => _leaveCardThen(() {
    _showDraft(draft, saved: false);
    onShown?.call();
  });

  /// Shows [draft] for review once this card is saved. If this card cannot
  /// be saved (it is unfinished or does not compile), it stays, and
  /// [onRefused] is called. With [discardCurrent], this card is dropped
  /// instead of saved.
  void openForReview(CardDraft draft, {void Function()? onRefused, bool discardCurrent = false}) {
    void show() => _showDraft(draft, saved: false, review: true);
    if (discardCurrent) {
      _autosaveTimer.stop();
      show();
    } else {
      _leaveCardThen(show, onRefused: onRefused);
    }
  }

  void discardIfShowing(int deletedNoteId) {
    if (noteId == deletedNoteId) {
      _autosaveTimer.stop();
      _startNewCard(blank.name);
    }
  }

  /// Runs [action] once this card is saved or may be left. A card that has
  /// changed since its last render is rendered first, so a compile error
  /// keeps it on screen instead of losing it.
  /// [onRefused] is called when the card has to stay.
  void _leaveCardThen(void Function() action, {void Function()? onRefused}) {
    if (!canLeaveCard()) {
      onRefused?.call();
      return;
    }
    if (_lastRenderOk || !isSavable) {
      _finishLeaving(action);
      return;
    }
    _leaveAction = action;
    _onLeaveRefused = onRefused;
    _renderTimer.stop();
    requestRender();
  }

  void _finishLeaving(void Function() action) {
    flush();
    action();
  }

  void _onSourceChanged() {
    if (_restoring) return;
    _lastRenderOk = false;
    _autosaveTimer.stop();
    _renderTimer.start();
    _draftTimer.start();
    notifyListeners();
  }

  void _onMetadataChanged() {
    if (_restoring) return;
    _draftTimer.start();
    _scheduleAutosave();
  }

  void _scheduleAutosave() {
    if (_lastRenderOk && _mayAutosave) _autosaveTimer.start();
    notifyListeners();
  }

  void _autosave() {
    if (_mayAutosave) {
      _savedSnapshot = _snapshot;
      saveQueue.enqueue(currentDraft());
    }
    notifyListeners();
  }

  /// Saves now anything waiting for the autosave pause.
  void flush() {
    _autosaveTimer.stop();
    if (_mayAutosave) _autosave();
  }

  void onSaveRejected(CardDraft draft) {
    if (draft.sourceId == sourceId && snapshotOf(draft) == _savedSnapshot) _savedSnapshot = null;
    notifyListeners();
  }

  void onSaved(CardDraft draft, SaveResult result) {
    if (draft.sourceId == sourceId) noteId = result.noteId;
    rememberDeck(draft.deckName);
    addKnownTags(draft.tags);
    notifyListeners();
  }

  void saveDraft() {
    final draft = currentDraft();
    draftStore.save(draft);
    if (reviewing) reviewFolder.put(draft);
  }

  void requestRender() => _render.request();

  Future<CardRender> _renderJob() {
    final sources = _renderingSources = (front.text, back.text);
    return service.render(sources.$1, sources.$2);
  }

  void _onRendered(CardRender cardRender) {
    frontImage = frontImage.next(cardRender.front.svg);
    backImage = backImage.next(cardRender.back.svg);
    front.diagnostics = cardRender.front.diagnostics;
    back.diagnostics = cardRender.back.diagnostics;
    frontMessage = FieldMessage.fromDiagnostics(cardRender.front.diagnostics);
    backMessage = FieldMessage.fromDiagnostics(cardRender.back.diagnostics);
    notifyListeners();
    // The text changed while this compiled; a render of the new text follows.
    if (_renderingSources != (front.text, back.text)) return;
    _lastRenderOk = cardRender.ok;
    final leaveAction = _leaveAction;
    final onRefused = _onLeaveRefused;
    _leaveAction = _onLeaveRefused = null;
    if (leaveAction == null) {
      _scheduleAutosave();
    } else if (cardRender.ok) {
      _finishLeaving(leaveAction);
    } else {
      (cardRender.front.ok ? backFocus : frontFocus).requestFocus();
      onRefused?.call();
    }
  }

  void _onRenderCrashed(Object error) {
    _leaveAction = _onLeaveRefused = null;
    frontMessage = FieldMessage.problem('$error');
    notifyListeners();
  }

  void setPhone(bool on) {
    phone = on;
    notifyListeners();
  }

  void setDeckNames(Iterable<String> names) {
    deckNames = ({...names, deckName}.toList()..sort());
    notifyListeners();
  }

  void rememberDeck(String name) {
    if (name.isNotEmpty && !deckNames.contains(name)) setDeckNames([...deckNames, name]);
  }

  void setKnownTags(Iterable<String> names) {
    knownTags = names.toSet().toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    notifyListeners();
  }

  void addKnownTags(Iterable<String> names) => setKnownTags([...knownTags, ...names]);

  List<String> deckSuggestions(TextEditingValue value) {
    final typed = value.text.trim().toLowerCase();
    return [
      for (final name in deckNames)
        if (name.toLowerCase().contains(typed)) name,
    ];
  }

  /// The word the caret is at the end of in the tags field.
  static String currentTagWord(TextEditingValue value) {
    final caret = value.selection.isValid ? value.selection.extentOffset : value.text.length;
    final before = value.text.substring(0, caret);
    if (before.isEmpty || before.endsWith(' ')) return '';
    return before.split(' ').last;
  }

  List<String> tagSuggestions(TextEditingValue value) {
    final word = currentTagWord(value).toLowerCase();
    if (word.isEmpty) return const [];
    final present = parseTags(value.text).toSet();
    return [
      for (final tag in knownTags)
        if (tag.toLowerCase().startsWith(word) && !present.contains(tag)) tag,
    ];
  }

  void insertTag(String tag) {
    final value = tags.value;
    final caret = value.selection.isValid ? value.selection.extentOffset : value.text.length;
    final word = currentTagWord(value);
    final before = '${value.text.substring(0, caret - word.length)}$tag ';
    final after = value.text.substring(caret).trimLeft();
    tags.value = TextEditingValue(
      text: before + after,
      selection: TextSelection.collapsed(offset: before.length),
    );
  }

  void chooseDeck(String name) {
    deck.value = TextEditingValue(
      text: name,
      selection: TextSelection.collapsed(offset: name.length),
    );
  }

  @override
  void dispose() {
    for (final timer in [_renderTimer, _autosaveTimer, _draftTimer]) {
      timer.stop();
    }
    _render.close();
    for (final controller in [front, back, deck, tags]) {
      controller.dispose();
    }
    for (final focus in [frontFocus, backFocus, deckFocus, tagsFocus]) {
      focus.dispose();
    }
    super.dispose();
  }
}
