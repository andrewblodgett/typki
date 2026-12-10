/// The app's root widget: the look, the navigator that menus and dialogs
/// open in, and the shell.
library;

import 'package:flutter/widgets.dart';

import 'app_state.dart';
import 'look.dart';
import 'shell.dart';
import 'widgets.dart';

class TypkiApp extends StatelessWidget {
  const TypkiApp({super.key, required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) {
      final look = Look(app.theme);
      return LookScope(
        look: look,
        child: WidgetsApp(
          title: 'Typki',
          color: look.theme.accent,
          debugShowCheckedModeBanner: false,
          textStyle: look.ui,
          pageRouteBuilder: <T>(RouteSettings settings, WidgetBuilder builder) =>
              PageRouteBuilder<T>(
                settings: settings,
                pageBuilder: (context, _, _) => builder(context),
              ),
          home: Shell(app: app),
          builder: (context, navigator) => ScrollConfiguration(
            behavior: const TypkiScrollBehavior(),
            child: DefaultSelectionStyle(
              selectionColor: look.theme.selection,
              cursorColor: look.theme.accent,
              child: navigator!,
            ),
          ),
        ),
      );
    },
  );
}

/// Shown instead of the app when it cannot start, like a library folder it
/// cannot use or no Typst to compile with.
class StartupProblem extends StatelessWidget {
  const StartupProblem({super.key, required this.message, required this.look});

  final String message;
  final Look look;

  @override
  Widget build(BuildContext context) => LookScope(
    look: look,
    child: WidgetsApp(
      color: look.theme.accent,
      debugShowCheckedModeBanner: false,
      builder: (context, _) => ColoredBox(
        color: look.theme.chrome,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Text(message, style: look.ui.copyWith(fontSize: 16)),
          ),
        ),
      ),
    ),
  );
}
