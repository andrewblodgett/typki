/// The app's parts in one place, and what happens between them: connecting
/// to Anki, the status bar, cards Anki refused, cards agents drafted, and the
/// header changing on disk.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../core/anki/gateway.dart';
import '../core/card_service.dart';
import '../core/domain/card.dart';
import '../core/library/drafts.dart';
import '../core/library/shortcut_settings.dart';
import '../core/rerender.dart';
import '../core/settings.dart';
import '../core/typst_syntax/catalog.dart';
import 'background.dart';
import 'background_rerender.dart';
import 'browse_session.dart';
import 'capture_session.dart';
import 'folder_watcher.dart';
import 'global_session.dart';
import 'keys.dart';
import 'save_queue.dart';
import 'themes.dart';

const reconnectInterval = Duration(seconds: 5);
const setupReconnectInterval = Duration(milliseconds: 1500);
const noticeDuration = Duration(seconds: 4);
const draftFileName = 'draft.json';
const rejectedDirectoryName = 'rejected';

enum AppPage { capture, browse, global }

/// Where the app keeps what it needs between runs.
final class AppPaths {
  const AppPaths({required this.state, required this.settings});

  /// The folder of the draft, outbox, rejected cards and cards to review.
  final Directory state;
  final AppSettings settings;
}

class AppState extends ChangeNotifier {
  AppState({
    required this.service,
    required this.paths,
    required this.shortcuts,
    this.catalog = const Catalog(),
    bool? showSetup,
  }) : theme = findTheme(paths.settings.theme),
       outbox = DraftFolder(Directory('${paths.state.path}/$outboxDirectoryName')),
       rejected = DraftFolder(Directory('${paths.state.path}/$rejectedDirectoryName')),
       review = DraftFolder(Directory('${paths.state.path}/$reviewDirectoryName')) {
    _offerSetup = showSetup ?? !paths.settings.ankiConnectedOnce;
    saveQueue = SaveQueue(service, outbox)
      ..onSaved = _onCardSaved
      ..onRejected = _onSaveRejected
      ..onWentOffline = _onWentOffline
      ..addListener(notifyListeners);
    capture = CaptureSession(
      service: service,
      saveQueue: saveQueue,
      draftStore: DraftStore(File('${paths.state.path}/$draftFileName')),
      reviewFolder: review,
      catalog: () => catalog,
      theme: theme,
    )..onReviewDone = _afterReview;
    browse = BrowseSession(service)
      ..onAnkiUnreachable = _onWentOffline
      ..onError = showNoticeFor;
    global = GlobalSession(service: service, catalog: () => catalog, theme: theme);
    rerender = BackgroundRerender(Rerenderer(service))..addListener(notifyListeners);
    _reconnect = Debouncer(reconnectInterval, connectToAnki);
    _noticeTimer = Debouncer(noticeDuration, _clearNotice);
    final problems = [
      ...shortcuts.problems,
      for (final MapEntry(:key, :value) in shortcuts.keysByAction.entries)
        if (parseKeys(value) == null) "$settingsFileName: shortcut '$key' is not a key: '$value'",
    ];
    if (problems.isNotEmpty) showNotice(problems.join('; '));
  }

  final CardService service;
  final AppPaths paths;
  final ShortcutSettings shortcuts;

  /// Typst's functions and symbols, filled in once Typst has been asked.
  Catalog catalog;

  final DraftFolder outbox;

  /// Cards Anki refused after you had moved on from them.
  final DraftFolder rejected;

  /// Cards agents drafted with `typki add --draft`.
  final DraftFolder review;

  late final SaveQueue saveQueue;
  late final CaptureSession capture;
  late final BrowseSession browse;
  late final GlobalSession global;
  late final BackgroundRerender rerender;
  late final Debouncer _reconnect;
  late final Debouncer _noticeTimer;
  final _watchers = <FolderWatcher>[];

  TypkiTheme theme;
  AppPage page = AppPage.capture;
  bool ankiConnected = false;
  bool setupVisible = false;
  Object? setupError;
  String notice = '';
  late bool _offerSetup;
  bool _disposed = false;

  /// Restores the last card, watches the library and review folders, and
  /// connects to Anki.
  void start() {
    capture.restore(capture.draftStore.load());
    _watchers
      ..add(FolderWatcher(service.library.root, onLibraryChanged, recursive: true))
      ..add(FolderWatcher(review.directory, notifyListeners));
    unawaited(connectToAnki());
  }

  // --- pages ---

  void showPage(AppPage next) {
    if (next == page) return;
    final previous = page;
    if (previous == AppPage.global) {
      global.flushWrites();
      if (ankiConnected) rerender.request();
    }
    page = next;
    if (next == AppPage.browse) {
      capture.flush();
      unawaited(browse.reload());
    }
    if (next == AppPage.global) global.setSample(capture.front.text, capture.back.text);
    notifyListeners();
  }

  void showCapture() {
    showPage(AppPage.capture);
    capture.frontFocus.requestFocus();
  }

  void focusSearch() {
    showPage(AppPage.browse);
    browse.focusSearch();
  }

  void newCard() {
    showPage(AppPage.capture);
    capture.newCard();
  }

  void chooseTheme(TypkiTheme chosen) {
    theme = chosen;
    capture.theme = chosen;
    global.theme = chosen;
    paths.settings
      ..theme = chosen.name
      ..save();
    notifyListeners();
  }

  /// How opaque the window stays when the theme is frosted glass.
  double get frostOpacity => paths.settings.frostOpacity;

  void setFrostOpacity(double opacity) {
    paths.settings
      ..frostOpacity = opacity
      ..save();
    notifyListeners();
  }

  void dismissSetup() {
    setupVisible = false;
    capture.frontFocus.requestFocus();
    notifyListeners();
  }

  // --- the status bar ---

  void showNotice(String message) {
    notice = message;
    _noticeTimer.start();
    notifyListeners();
  }

  void showNoticeFor(Object error) => showNotice('$error');

  void _clearNotice() {
    notice = '';
    notifyListeners();
  }

  int get rejectedCount => setupVisible ? 0 : rejected.count();

  int get reviewCount => setupVisible ? 0 : review.count();

  String get indicator {
    if (setupVisible) return '';
    final queued = outbox.count();
    return [
      if (!ankiConnected) queued > 0 ? 'Offline · $queued queued' : 'Offline',
      if (rerender.total > 0)
        'Re-rendering ${rerender.done}/${rerender.total}'
      else if (rerender.failed > 0)
        '${rerender.failed} cards not re-rendered',
      if (notice.isNotEmpty) notice,
    ].join(' · ');
  }

  // --- Anki ---

  Future<void> connectToAnki() async {
    try {
      await service.prepareAnki();
      final decks = await service.gateway.deckNames();
      final tags = await service.gateway.getTags();
      if (!_disposed) _onAnkiReady(decks, tags);
    } catch (error) {
      if (!_disposed) _onAnkiUnavailable(error);
    }
  }

  void _onAnkiReady(List<String> decks, List<String> tags) {
    ankiConnected = true;
    _offerSetup = false;
    if (!paths.settings.ankiConnectedOnce) {
      paths.settings
        ..ankiConnectedOnce = true
        ..save();
    }
    if (setupVisible) dismissSetup();
    capture
      ..setDeckNames(decks)
      ..setKnownTags(tags);
    saveQueue.goOnline();
    rerender.request();
    if (page == AppPage.browse) unawaited(browse.reload());
    notifyListeners();
  }

  void _onAnkiUnavailable(Object error) {
    ankiConnected = false;
    if (_offerSetup) {
      _offerSetup = false;
      setupVisible = true;
    }
    if (setupVisible) {
      setupError = error;
      _reconnect.start(setupReconnectInterval);
    } else {
      if (error is! AnkiUnavailableError) showNotice('$error');
      _reconnect.start();
    }
    notifyListeners();
  }

  void _onWentOffline() {
    ankiConnected = false;
    _reconnect.start();
    notifyListeners();
  }

  void _onSaveRejected(CardDraft draft) {
    if (draft.sourceId != capture.sourceId) rejected.put(draft);
    capture.onSaveRejected(draft);
    notifyListeners();
  }

  void _onCardSaved(CardDraft draft, SaveResult result) {
    rejected.remove(draft.sourceId);
    capture.onSaved(draft, result);
    if (page == AppPage.browse) unawaited(browse.reload());
    notifyListeners();
  }

  /// Shows the oldest card Anki refused, so you can see why and fix it.
  void reopenRejected() {
    final drafts = rejected.drafts();
    if (drafts.isEmpty) return;
    final draft = drafts.first;
    showPage(AppPage.capture);
    capture.reopenUnsaved(
      draft,
      onShown: () {
        rejected.remove(draft.sourceId);
        notifyListeners();
      },
    );
  }

  /// Shows the oldest card an agent drafted, for review. If the card being
  /// written cannot be saved, it stays and [onRefused] is called; with
  /// [discardCurrent] it is dropped instead.
  void openReview({void Function()? onRefused, bool discardCurrent = false}) {
    final drafts = review.drafts();
    if (drafts.isEmpty) return;
    showPage(AppPage.capture);
    capture.openForReview(drafts.first, onRefused: onRefused, discardCurrent: discardCurrent);
  }

  /// After a reviewed card is saved or discarded: the next one, or a new card.
  /// The reviewed card has already been sent or thrown away, so the next one
  /// replaces it without saving it again.
  void _afterReview() {
    final next = review.drafts().where((draft) => draft.sourceId != capture.sourceId);
    if (next.isEmpty) {
      capture.startBlankCard();
    } else {
      capture.openForReview(next.first, discardCurrent: true);
    }
    notifyListeners();
  }

  Future<void> openNote(int noteId) async {
    try {
      final card = await service.open(noteId);
      capture.loadCard(card);
      showPage(AppPage.capture);
    } catch (error) {
      showNoticeFor(error);
    }
  }

  Future<void> deleteNote(int noteId) async {
    capture.discardIfShowing(noteId);
    try {
      await service.delete(noteId);
      browse.removeNote(noteId);
      showNotice('Deleted');
    } catch (error) {
      showNoticeFor(error);
    }
  }

  // --- the library ---

  void onLibraryChanged() {
    capture
      ..refreshTemplates()
      ..requestRender();
    global.onLibraryChanged();
  }

  /// Saves what can be saved before the app goes: the card being written,
  /// the header, and the draft.
  void flushBeforeClosing() {
    capture
      ..flush()
      ..saveDraft();
    global.flushWrites();
    rerender.cancel();
  }

  @override
  void dispose() {
    _disposed = true;
    _reconnect.stop();
    _noticeTimer.stop();
    for (final watcher in _watchers) {
      unawaited(watcher.close());
    }
    capture.dispose();
    browse.dispose();
    global.dispose();
    saveQueue.dispose();
    rerender.dispose();
    super.dispose();
  }
}
