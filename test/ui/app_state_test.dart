/// The app's behavior below the widgets: saving, browsing, the header,
/// working offline, restarting, and reviewing agent drafts. These are the
/// Qt app's UI smoke tests, run against the sessions the pages draw.
library;

import 'dart:io';

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:typki/core/anki/ankiconnect.dart';
import 'package:typki/core/anki/fake_anki.dart';
import 'package:typki/core/anki/gateway.dart';
import 'package:typki/core/anki/note_type.dart';
import 'package:typki/core/card_service.dart';
import 'package:typki/core/domain/card.dart';
import 'package:typki/core/library/drafts.dart';
import 'package:typki/core/library/shortcut_settings.dart';
import 'package:typki/core/settings.dart';
import 'package:typki/ui/app_state.dart';
import 'package:typki/ui/browse_session.dart';
import 'package:typki/ui/capture_session.dart';
import 'package:typki/ui/save_queue.dart';
import 'package:typki/ui/setup_page.dart';

import '../support.dart';

const waitLimit = Duration(seconds: 15);

/// Waits until [condition] holds, checking every few milliseconds.
Future<void> eventually(bool Function() condition, {String reason = ''}) async {
  final deadline = DateTime.now().add(waitLimit);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) fail('Timed out waiting. $reason');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

/// Like [eventually], for a condition that has to ask Anki.
Future<void> eventuallyAsync(Future<bool> Function() condition) async {
  final deadline = DateTime.now().add(waitLimit);
  while (!await condition()) {
    if (DateTime.now().isAfter(deadline)) fail('Timed out waiting.');
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

/// Lets timers that might wrongly save something run out.
Future<void> pause() => Future<void>.delayed(const Duration(milliseconds: 800));

/// An AnkiConnect gateway that can be switched off, as if Anki had quit.
class SwitchableGateway extends AnkiConnectGateway {
  SwitchableGateway({required super.url, this.reportedVersion});

  bool offline = false;
  final int? reportedVersion;

  @override
  Future<Object?> invoke(String action, [Map<String, Object?> params = const {}]) {
    if (offline) throw const AnkiUnavailableError('Anki is not running');
    if (action == 'version' && reportedVersion != null) return Future.value(reportedVersion);
    return super.invoke(action, params);
  }
}

/// A fake Anki and the app's state on it, in a temporary folder.
final class Harness {
  Harness._(this.root, this.anki, this.gateway, this.service);

  static Future<Harness> start({int? reportedVersion}) async {
    final root = await Directory.systemTemp.createTemp('typki_ui_');
    final anki = await TestAnki.start(root);
    final gateway = SwitchableGateway(url: anki.fakeAnki.url, reportedVersion: reportedVersion);
    final service = CardService(gateway, anki.library, anki.service.renderer);
    return Harness._(root, anki, gateway, service);
  }

  final Directory root;
  final TestAnki anki;
  final SwitchableGateway gateway;
  final CardService service;
  final _apps = <AppState>[];

  Map<int, FakeNote> get notes => anki.anki.notes;

  /// An app as it starts, keeping its state in [stateName].
  AppState launch({String stateName = 'state', bool showSetup = false}) {
    final state = Directory('${root.path}/$stateName')..createSync(recursive: true);
    final app = AppState(
      service: service,
      paths: AppPaths(state: state, settings: AppSettings(File('${state.path}/settings.json'))),
      shortcuts: loadShortcuts(anki.library.root),
      showSetup: showSetup,
    )..start();
    _apps.add(app);
    return app;
  }

  Future<void> close() async {
    for (final app in _apps) {
      app.dispose();
    }
    await anki.fakeAnki.close();
    await root.delete(recursive: true);
  }
}

CardDraft cardFor(String front, String back, {List<String> tags = const []}) =>
    CardDraft(deckName: 'Real Analysis', templateName: '', tags: tags, front: front, back: back);

void typeCard(AppState app, String deck, String front, [String back = '']) {
  app.capture
    ..deck.text = deck
    ..front.text = front
    ..back.text = back;
}

Iterable<FakeNote> notesWithFront(Harness harness, String front) =>
    harness.notes.values.where((note) => note.fields[frontSourceField] == front);

FakeNote onlyNote(Harness harness) => harness.notes.values.single;

void main() {
  late Harness harness;
  late AppState app;

  setUp(() async {
    harness = await Harness.start();
    app = harness.launch();
    await eventually(() => app.ankiConnected, reason: 'connecting');
  });

  tearDown(() => harness.close());

  group('saving', () {
    test('typing autosaves and shows Saved', () async {
      typeCard(app, 'Real Analysis', '*Define* a Cauchy sequence.', r'$ forall epsilon > 0 $');
      await eventually(() => harness.notes.length == 1);
      await eventually(() => app.capture.saveStatus == savedStatus);
      final stored = onlyNote(harness);
      expect(stored.deckName, 'Real Analysis');
      expect(stored.fields[backSourceField], r'$ forall epsilon > 0 $');
    });

    test('further edits update the same note', () async {
      typeCard(app, 'Real Analysis', 'Heine Borel', 'closed and bounded');
      await eventually(() => harness.notes.length == 1);
      app.capture
        ..back.text = 'closed and bounded iff compact'
        ..tags.text = 'topology';
      await eventually(
        () => onlyNote(harness).fields[backSourceField] == 'closed and bounded iff compact',
      );
      await eventually(() => onlyNote(harness).tags.join() == 'topology');
      expect(harness.notes, hasLength(1));
    });

    test('a card that does not compile is not saved', () async {
      typeCard(app, 'Real Analysis', 'fine\n\$ nosuchthing(x) \$', 'back');
      await eventually(() => app.capture.frontMessage.text.startsWith('Line 2:'));
      expect(app.capture.backMessage.text, isEmpty);
      await pause();
      expect(harness.notes, isEmpty);
    });

    test('switching template discards the current card', () async {
      final capture = app.capture;
      typeCard(app, 'Real Analysis', 'half written card');
      capture.chooseTemplate('Theorem');
      expect(capture.front.text, '#Theorem[«name»][«statement»]');
      expect(capture.front.selection.textInside(capture.front.text), '«name»');
      expect(capture.back.text, isEmpty);
      expect(capture.tags.text.split(' ').last, 'Theorem');
      typeCard(app, 'Real Analysis', 'complete card', 'with an answer');
      capture.chooseTemplate('Definition');
      expect(capture.front.text, '#Definition[«term»][«body»]');
      await pause();
      expect(harness.notes, isEmpty);
      capture
        ..front.text = '#Definition[Field][a commutative division ring]'
        ..back.text = 'Example: the rationals.';
      await eventually(() => harness.notes.length == 1);
      expect(onlyNote(harness).tags, contains('Definition'));
    });

    test('a new card saves the last one at once and resets', () async {
      final capture = app.capture;
      typeCard(app, 'Real Analysis', 'quick card', 'answer');
      await eventually(() => capture.lastRenderOk);
      final firstSource = capture.sourceId;
      app.newCard();
      expect(capture.sourceId, isNot(firstSource));
      expect(capture.front.text, isEmpty);
      expect(capture.deckName, 'Real Analysis');
      await eventually(() => notesWithFront(harness, 'quick card').length == 1);
    });

    test('a new card right after typing saves once it has rendered', () async {
      typeCard(app, 'Real Analysis', 'typed fast', 'answer');
      app.newCard();
      await eventually(() => app.capture.front.text.isEmpty);
      await eventually(() => notesWithFront(harness, 'typed fast').length == 1);
    });

    test('a card without a back is kept and never saved', () async {
      typeCard(app, 'Real Analysis', 'front only');
      app.newCard();
      expect(app.capture.front.text, 'front only');
      expect(app.capture.backMessage.text, isNotEmpty);
      await pause();
      expect(harness.notes, isEmpty);
    });

    test('a new card keeps an unfilled template but resets a blank one', () async {
      final capture = app.capture;
      capture.chooseTemplate('Theorem');
      app.newCard();
      expect(capture.front.text, '#Theorem[«name»][«statement»]');
      capture.chooseTemplate('Theorem');
      capture.back.text = 'proof';
      app.newCard();
      expect(capture.front.text, '#Theorem[«name»][«statement»]');
      expect(capture.frontMessage.text, isNotEmpty);
      capture.startBlankCard();
      app.newCard();
      expect(capture.front.text, isEmpty);
    });

    test('a new card keeps a card that does not compile', () async {
      typeCard(app, 'Real Analysis', r'$ nope $', 'back');
      app.newCard();
      await eventually(() => app.capture.frontMessage.text.startsWith('Line 1:'));
      expect(app.capture.front.text, r'$ nope $');
      expect(harness.notes, isEmpty);
    });
  });

  group('browse', () {
    test('opening a card from browse edits it in place', () async {
      typeCard(app, 'Real Analysis', 'Bolzano Weierstrass', 'bounded sequences converge');
      await eventually(() => harness.notes.length == 1);
      app
        ..newCard()
        ..focusSearch();
      app.browse.query.text = 'Bolzano';
      await eventually(() => app.browse.cards.length == 1 && app.browse.summary == '1 card');
      await app.openNote(app.browse.cards.single.card.noteId);
      expect(app.capture.front.text, 'Bolzano Weierstrass');
      expect(app.page, AppPage.capture);
      app.capture.back.text = 'every bounded sequence has a convergent subsequence';
      await eventually(
        () => onlyNote(harness).fields[backSourceField]!.startsWith('every bounded'),
      );
      expect(harness.notes, hasLength(1));
    });

    test('lists the newest first and filters as you type', () async {
      for (final front in ['alpha card', 'beta card', 'gamma card']) {
        await harness.service.save(cardFor(front, ''));
      }
      app.showPage(AppPage.browse);
      await eventually(() => app.browse.cards.length == 3);
      final newest = harness.notes.keys.reduce((a, b) => a > b ? a : b);
      expect(app.browse.cards.first.card.noteId, newest);
      expect(app.browse.summary, '3 cards');
      app.browse.query.text = 'beta';
      await eventually(() => app.browse.summary == '1 card');
      app.browse.query.text = 'beta nothinglikethis';
      await eventually(() => app.browse.summary == 'No cards match');
    });

    test('loads more cards a page at a time', () async {
      for (var index = 0; index < 95; index++) {
        await harness.service.save(cardFor('card number $index', ''));
      }
      app.showPage(AppPage.browse);
      await eventually(() => app.browse.cards.length == browsePageSize);
      await app.browse.loadMore();
      expect(app.browse.cards, hasLength(2 * browsePageSize));
      await app.browse.loadMore();
      expect(app.browse.cards, hasLength(95));
    });

    test('shows a card edited just before switching to it', () async {
      typeCard(app, 'Real Analysis', 'brand new card', 'answer');
      await eventually(() => app.capture.lastRenderOk);
      app.showPage(AppPage.browse);
      await eventually(() => app.browse.cards.length == 1);
      app.showPage(AppPage.capture);
      app.capture.tags.text = 'fresh-tag';
      app.showPage(AppPage.browse);
      await eventually(() => app.browse.cards.single.card.tags.contains('fresh-tag'));
    });

    test('deleting a card removes it from Anki and the list', () async {
      final doomed = (await harness.service.save(cardFor('delete me', ''))).noteId;
      await harness.service.save(cardFor('keep me', ''));
      app.showPage(AppPage.browse);
      await eventually(() => app.browse.cards.length == 2);
      await app.deleteNote(doomed);
      expect(harness.notes.keys, isNot(contains(doomed)));
      expect(app.browse.cards, hasLength(1));
      expect(app.notice, 'Deleted');
    });
  });

  group('the header', () {
    test('leaving Global re-renders cards in the background', () async {
      for (var index = 0; index < 30; index++) {
        await harness.service.save(cardFor('#defn[Term $index][meaning]', ''));
      }
      final reviewed = harness.notes.keys.first;
      harness.notes[reviewed]!.reviewCount = 4;
      app.showPage(AppPage.global);
      final header = app.global.header;
      header.text = header.text.replaceFirst('[*#term.* #body]', '[_#term:_ #body]');
      app.showPage(AppPage.capture);
      await eventuallyAsync(
        () async => (await app.rerender.rerenderer.staleness()).staleCount == 0,
      );
      expect(harness.notes[reviewed]!.reviewCount, 4);
      expect(harness.notes, hasLength(30));
    });

    test('a broken header leaves cards untouched', () async {
      for (var index = 0; index < 3; index++) {
        await harness.service.save(cardFor('#defn[Broken $index][x]', ''));
      }
      final before = {
        for (final MapEntry(:key, :value) in harness.notes.entries) key: Map.of(value.fields),
      };
      replaceDefn(harness.anki.library, '#let defn(term, body) = [#nope]');
      app
        ..showPage(AppPage.global)
        ..showPage(AppPage.capture);
      await eventually(() => app.rerender.failed == 3);
      expect(app.indicator, contains('3 cards not re-rendered'));
      expect({
        for (final MapEntry(:key, :value) in harness.notes.entries) key: value.fields,
      }, before);
    });

    test('Global shows the header and saves edits to it', () async {
      typeCard(app, 'Real Analysis', '#defn[Field][complete]', 'back');
      app.showPage(AppPage.global);
      expect(app.global.header.text, contains('New Computer Modern'));
      app.global.header.text = '${app.global.header.text}#let shiny = [new]\n';
      await eventually(() => harness.anki.library.readHeader().contains('#let shiny'));
    });

    test('capitalized header functions become templates', () async {
      final library = harness.anki.library;
      library.writeHeader(
        '${library.readHeader()}#let Lemma(statement) = [*Lemma.* #statement]\n'
        '#let helper(x) = x\n',
      );
      await eventually(() => app.capture.templates.any((template) => template.name == 'Lemma'));
      expect(app.capture.templates.map((template) => template.name), isNot(contains('helper')));
    });

    test('a header error is shown with its line', () async {
      app.showPage(AppPage.global);
      app.global.header.text = '#set text(size: 12pt)\n#let broken = (\n';
      await eventually(() => app.global.message.text.startsWith('Line 2:'));
      final error = app.global.message.jumpTo!;
      app.global.header.jumpTo(error.line!, error.column ?? 1);
      final caret = app.global.header.selection.baseOffset;
      expect('\n'.allMatches(app.global.header.text.substring(0, caret)), hasLength(1));
    });

    test('an edit to the header on disk reloads Global', () async {
      app.showPage(AppPage.global);
      final library = harness.anki.library;
      library.writeHeader('${library.readHeader()}#let external = 1\n');
      await eventually(() => app.global.header.text.contains('#let external'));
    });
  });

  group('offline', () {
    test('cards written offline sync when Anki returns, without duplicates', () async {
      harness.gateway.offline = true;
      final capture = app.capture;
      for (var index = 0; index < 3; index++) {
        typeCard(app, 'Real Analysis', 'offline card $index', 'back');
        await eventually(() => capture.lastRenderOk);
        app.newCard();
      }
      await eventually(() => app.outbox.count() == 3);
      await eventually(() => app.indicator.startsWith('Offline · 3 queued'));
      expect(harness.notes, isEmpty);
      harness.gateway.offline = false;
      await app.connectToAnki();
      await eventually(() => harness.notes.length == 3);
      await eventually(() => app.outbox.count() == 0 && app.saveQueue.idle);
      await app.connectToAnki();
      await pause();
      final fronts = [for (final note in harness.notes.values) note.fields[frontSourceField]]
        ..sort();
      expect(fronts, ['offline card 0', 'offline card 1', 'offline card 2']);
    });

    test('a card written offline says it is queued', () async {
      harness.gateway.offline = true;
      typeCard(app, 'Real Analysis', 'waiting', 'back');
      await eventually(() => app.capture.saveStatus == queuedStatus);
    });

    test('the outbox survives a restart', () async {
      DraftFolder(Directory('${harness.root.path}/restart/$outboxDirectoryName'))
          .put(cardFor('queued before restart', ''));
      harness.launch(stateName: 'restart');
      await eventually(() => harness.notes.length == 1);
    });
  });

  group('restarting', () {
    test('the card being written comes back after a restart', () async {
      typeCard(app, 'Real Analysis', 'unsaved thought', 'half written');
      app.flushBeforeClosing();
      final restarted = harness.launch();
      expect(restarted.capture.front.text, 'unsaved thought');
      expect(restarted.capture.sourceId, app.capture.sourceId);
    });

    test('setup is shown until Anki answers', () async {
      harness.gateway.offline = true;
      final firstRun = harness.launch(stateName: 'first', showSetup: true);
      await eventually(() => firstRun.setupVisible);
      expect(stepsFor(firstRun.setupError), installSteps);
      expect(firstRun.indicator, isEmpty);
      harness.gateway.offline = false;
      await eventually(() => firstRun.ankiConnected);
      expect(firstRun.setupVisible, isFalse);
      expect(firstRun.paths.settings.ankiConnectedOnce, isTrue);
    });

    test('setup explains an outdated AnkiConnect and can be skipped', () async {
      final old = await Harness.start(reportedVersion: 5);
      addTearDown(old.close);
      final firstRun = old.launch(showSetup: true);
      await eventually(() => firstRun.setupVisible);
      expect(stepsFor(firstRun.setupError), updateSteps);
      firstRun.dismissSetup();
      expect(firstRun.setupVisible, isFalse);
    });

    test('setup stays hidden when Anki is already running', () async {
      final firstRun = harness.launch(stateName: 'first', showSetup: true);
      await eventually(() => firstRun.ankiConnected);
      expect(firstRun.setupVisible, isFalse);
    });
  });

  group('rejected cards', () {
    test('a card Anki refuses after you left it is offered back', () async {
      await harness.service.save(cardFor('same front', 'first back'));
      expect(app.rejectedCount, 0);
      final capture = app.capture;
      typeCard(app, 'Real Analysis', 'same front', 'a different back');
      await eventually(() => capture.lastRenderOk);
      app.newCard();
      expect(capture.front.text, isEmpty);
      await eventually(() => app.rejectedCount == 1);
      app.reopenRejected();
      expect(capture.back.text, 'a different back');
      expect(app.rejectedCount, 0);
      await eventually(() => capture.saveStatus.startsWith(notSavedStatus));
      capture.front.text = 'a front of its own';
      await eventually(() => notesWithFront(harness, 'a front of its own').length == 1);
      await eventually(() => app.saveQueue.idle);
      expect(app.rejected.count(), 0);
      expect(harness.notes, hasLength(2));
    });

    test('refused cards are still offered after a restart', () async {
      DraftFolder(Directory('${harness.root.path}/restart/$rejectedDirectoryName'))
          .put(cardFor('rejected before restart', 'back'));
      final restarted = harness.launch(stateName: 'restart');
      await eventually(() => restarted.ankiConnected);
      expect(restarted.rejectedCount, 1);
    });
  });

  group('agent drafts', () {
    CardDraft agentDraft(String front) => cardFor(front, 'answer', tags: const ['agent']);

    test('a draft for review never saves itself', () async {
      app.review.put(agentDraft('drafted'));
      await eventually(() => app.reviewCount == 1);
      app.openReview();
      expect(app.capture.reviewing, isTrue);
      expect(app.capture.front.text, 'drafted');
      await eventually(() => app.capture.lastRenderOk);
      expect(app.capture.saveStatus, reviewStatus);
      app.capture.back.text = 'a better answer';
      await pause();
      expect(harness.notes, isEmpty);
      expect(app.review.drafts().single.back, 'a better answer');
    });

    test('saving a draft sends it and moves on to the next', () async {
      app.review
        ..put(agentDraft('first draft'))
        ..put(agentDraft('second draft'));
      app.openReview();
      final first = app.capture.front.text;
      await eventually(() => app.capture.lastRenderOk);
      app.newCard();
      await eventually(() => notesWithFront(harness, first).length == 1);
      expect(app.review.count(), 1);
      expect(app.capture.reviewing, isTrue);
      expect(app.capture.front.text, isNot(first));
    });

    test('discarding a draft removes it', () async {
      app.review.put(agentDraft('unwanted'));
      app
        ..openReview()
        ..capture.discardReview();
      expect(app.review.count(), 0);
      expect(app.capture.reviewing, isFalse);
      expect(app.capture.front.text, isEmpty);
      await pause();
      expect(harness.notes, isEmpty);
    });

    test('discarding a draft with more waiting sends nothing to Anki', () async {
      app.review
        ..put(agentDraft('unwanted'))
        ..put(agentDraft('next draft'));
      app.openReview();
      final discarded = app.capture.front.text;
      await eventually(() => app.capture.lastRenderOk);
      app.capture.discardReview();
      expect(app.capture.reviewing, isTrue);
      expect(app.capture.front.text, isNot(discarded));
      await pause();
      expect(harness.notes, isEmpty);
    });

    test('a saved draft is sent once, not again when the next one opens', () async {
      app.review
        ..put(agentDraft('first draft'))
        ..put(agentDraft('second draft'));
      app.openReview();
      final first = app.capture.front.text;
      await eventually(() => app.capture.lastRenderOk);
      app.newCard();
      await eventually(() => harness.notes.isNotEmpty);
      await pause();
      expect(harness.notes, hasLength(1));
      expect(notesWithFront(harness, first), hasLength(1));
    });

    test('a draft under review is still under review after a restart', () async {
      app.review.put(agentDraft('reviewed later'));
      app
        ..openReview()
        ..flushBeforeClosing();
      final restarted = harness.launch();
      expect(restarted.capture.reviewing, isTrue);
      expect(restarted.capture.front.text, 'reviewed later');
    });

    test('an unfinished card asks before it is thrown away for review', () async {
      app.review.put(agentDraft('waiting'));
      typeCard(app, 'Real Analysis', 'half written');
      var asked = 0;
      app.openReview(onRefused: () => asked++);
      expect(asked, 1);
      expect(app.capture.front.text, 'half written');
      app.openReview(discardCurrent: true);
      expect(app.capture.reviewing, isTrue);
      expect(app.capture.front.text, 'waiting');
      await pause();
      expect(harness.notes, isEmpty);
    });

    test('a card that does not compile asks too, once it has been rendered', () async {
      app.review.put(agentDraft('waiting'));
      typeCard(app, 'Real Analysis', r'$ nope $', 'back');
      var asked = 0;
      app.openReview(onRefused: () => asked++);
      await eventually(() => asked == 1);
      expect(app.capture.front.text, r'$ nope $');
    });

    test('a finished card is saved, and review opens without asking', () async {
      app.review.put(agentDraft('waiting'));
      typeCard(app, 'Real Analysis', 'finished', 'answer');
      var asked = 0;
      app.openReview(onRefused: () => asked++);
      await eventually(() => app.capture.reviewing);
      await eventually(() => notesWithFront(harness, 'finished').length == 1);
      expect(asked, 0);
    });
  });

  test('a changed look is remembered', () {
    expect(app.look.source, LookSource.cosmic);
    app.changeLook(app.look.copyWith(source: LookSource.oneTheme, theme: 'paper'));
    final saved = AppSettings.load(app.paths.settings.file);
    expect(LookSettings.fromJson(saved.look), app.look);
    expect(app.look.theme, 'paper');
  });
}
