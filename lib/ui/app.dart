/// The app's root widget: cosmic_kit's window and look around the shell.
library;

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/widgets.dart';

import 'app_state.dart';
import 'shell.dart';

class TypkiApp extends StatelessWidget {
  const TypkiApp({super.key, required this.app, required this.window, required this.desktop});

  final AppState app;
  final AppWindow window;
  final DesktopThemeWatcher desktop;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, shell) => CosmicApp(
      title: 'Typki',
      window: window,
      desktop: desktop,
      settings: app.look,
      child: shell!,
    ),
    child: Shell(app: app, window: window, desktop: desktop),
  );
}

/// Shown instead of the app when it cannot start, like a library folder it
/// cannot use or no Typst to compile with.
class StartupProblem extends StatelessWidget {
  const StartupProblem({
    super.key,
    required this.message,
    required this.look,
    required this.window,
    required this.desktop,
  });

  final String message;
  final LookSettings look;
  final AppWindow window;
  final DesktopThemeWatcher desktop;

  @override
  Widget build(BuildContext context) => CosmicApp(
    title: 'Typki',
    window: window,
    desktop: desktop,
    settings: look,
    child: Column(
      children: [
        TitleBar(
          window: window,
          child: Align(
            alignment: Alignment.centerRight,
            child: WindowButtons(window: window, onClose: window.close),
          ),
        ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Text(message),
            ),
          ),
        ),
      ],
    ),
  );
}
