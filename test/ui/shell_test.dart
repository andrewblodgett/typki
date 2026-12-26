/// The window's contents drawn whole: every page, the menu, and the keys.
library;

import 'dart:io';

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:typki/core/card_service.dart';
import 'package:typki/core/library/shortcut_settings.dart';
import 'package:typki/core/settings.dart';
import 'package:typki/ui/app.dart';
import 'package:typki/ui/app_state.dart';

import '../support.dart';

void main() {
  late Directory root;
  late TestAnki anki;
  late AppState app;

  // The test binding refuses all connections; the fake Anki is a real server.
  setUpAll(() => HttpOverrides.global = null);

  Future<void> show(WidgetTester tester) async {
    await tester.runAsync(() async {
      root = await Directory.systemTemp.createTemp('typki_shell_');
      anki = await TestAnki.start(root);
      final service = CardService(anki.service.gateway, anki.library, anki.service.renderer);
      app = AppState(
        service: service,
        paths: AppPaths(state: root, settings: AppSettings(File('${root.path}/settings.json'))),
        shortcuts: loadShortcuts(anki.library.root),
        showSetup: false,
      );
    });
    tester.view
      ..physicalSize = const Size(1280, 820)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      TypkiApp(
        app: app,
        window: AppWindow(),
        desktop: DesktopThemeWatcher.fixed(DesktopTheme.unknown),
      ),
    );
    await tester.pump();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      app.dispose();
      await anki.fakeAnki.close();
      await root.delete(recursive: true);
    });
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
  }

  testWidgets('the keys work on every page, whatever was clicked to get there', (tester) async {
    await show(tester);
    for (final page in AppPage.values) {
      app.capture.frontFocus.requestFocus();
      await tester.pump();
      await tester.tap(find.byKey(ValueKey('tab-${page.name}')));
      await tester.pump();
      expect(app.page, page);
      await press(tester, LogicalKeyboardKey.comma);
      expect(app.page, AppPage.settings, reason: 'from ${page.name}');
      app.showPage(AppPage.capture);
      await tester.pump();
    }
    await close(tester);
  });

  testWidgets('the keys work after leaving the page being typed in', (tester) async {
    await show(tester);
    app.showPage(AppPage.browse);
    await tester.pump();
    app.browse.searchFocus.requestFocus();
    await tester.pump();
    app.browse.searchFocus.unfocus();
    await tester.pump();
    await press(tester, LogicalKeyboardKey.comma);
    expect(app.page, AppPage.settings);
    await close(tester);
  });

  testWidgets('the menu shows the keys, and opens Settings', (tester) async {
    await show(tester);
    await tester.tap(find.byKey(const ValueKey('menu')));
    await tester.pump();
    expect(find.text('Ctrl+Q'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(MenuPanel), matching: find.text('Settings')));
    await tester.pump();
    expect(app.page, AppPage.settings);
    expect(find.text('Follow'), findsOneWidget);
    await close(tester);
  });
}
