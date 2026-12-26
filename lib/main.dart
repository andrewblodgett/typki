/// The Typki app. It takes the same options as the Qt app did:
/// `--library <folder>` (remembered for next time), `--anki-url <url>` and
/// `--fake-anki` for trying Typki out with an in-memory Anki.
library;

import 'dart:async';
import 'dart:io';

import 'package:args/args.dart';
import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/widgets.dart';

import 'core/anki/ankiconnect.dart';
import 'core/anki/fake_anki.dart';
import 'core/card_service.dart';
import 'core/library/shortcut_settings.dart';
import 'core/library/store.dart';
import 'core/render/compiler.dart';
import 'core/render/typst_cli.dart';
import 'core/settings.dart';
import 'core/typst_syntax/catalog.dart';
import 'ui/app.dart';
import 'ui/app_state.dart';
import 'ui/shell.dart';

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  final parser = ArgParser()
    ..addOption('library')
    ..addOption('anki-url', defaultsTo: defaultAnkiUrl)
    ..addFlag('fake-anki', negatable: false);
  final options = parser.parse(arguments);

  final settings = AppSettings.load(appSettingsFile(), qtSettings: qtSettingsFile());
  final look = LookSettings.fromJson(settings.look);
  final window = AppWindow();
  final desktop = DesktopThemeWatcher.standard();
  await CosmicApp.prepare(window: window, desktop: desktop, settings: look);
  void showProblem(String message) =>
      runApp(StartupProblem(message: message, look: look, window: window, desktop: desktop));

  if (options.option('library') case final requested?) {
    settings
      ..libraryPath = Directory(expandHome(requested)).absolute.path
      ..save();
  }
  final library = Library(Directory(settings.libraryPath ?? defaultLibrary().path));
  try {
    library.ensureLayout();
  } on FileSystemException catch (error) {
    return showProblem(
      'Typki cannot use the library folder ${library.root.path}: ${error.message}',
    );
  }

  final typst = TypstCli(locateTypst());
  final Renderer renderer;
  try {
    renderer = await Renderer.start(
      typst,
      libraryRoot: library.root,
      fontDirectories: [library.fontsDirectory],
    );
  } on TypstMissingError catch (error) {
    return showProblem('$error');
  }

  final fakeAnki = options.flag('fake-anki') ? await FakeAnkiConnect.start() : null;
  final gateway = AnkiConnectGateway(url: fakeAnki?.url ?? options.option('anki-url')!);
  final app = AppState(
    service: CardService(gateway, library, renderer),
    paths: AppPaths(state: stateDirectory(), settings: settings),
    shortcuts: loadShortcuts(library.root),
    showSetup: fakeAnki == null ? null : false,
  )..start();
  unawaited(queryCatalog(typst).then((catalog) => app.catalog = catalog));
  // Closing the window from the desktop saves first, like Quit does.
  window.onCloseRequested = () => quit(app, window);
  runApp(TypkiApp(app: app, window: window, desktop: desktop));
}
