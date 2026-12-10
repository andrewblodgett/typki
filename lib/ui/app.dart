/// The app's root widget: the look, the navigator that menus and dialogs
/// open in, and the shell, in the window's own frame.
library;

import 'package:flutter/widgets.dart';

import '../platform/window.dart';
import 'app_state.dart';
import 'look.dart';
import 'shell.dart';
import 'widgets.dart';

class TypkiApp extends StatefulWidget {
  const TypkiApp({super.key, required this.app, required this.window});

  final AppState app;
  final AppWindow window;

  @override
  State<TypkiApp> createState() => _TypkiAppState();
}

class _TypkiAppState extends State<TypkiApp> {
  /// What was last asked of the window: frosted or not.
  bool? _frostAsked;

  @override
  void initState() {
    super.initState();
    widget.app.addListener(_followTheme);
    widget.window.connect();
    _followTheme();
  }

  /// Frosts the window while the theme is frosted glass.
  void _followTheme() {
    final frosted = widget.app.theme.frosted;
    if (frosted == _frostAsked) return;
    _frostAsked = frosted;
    widget.window.setFrost(frosted);
  }

  @override
  void dispose() {
    widget.app.removeListener(_followTheme);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app, window = widget.window;
    return ListenableBuilder(
      listenable: Listenable.merge([app, window]),
      builder: (context, _) {
        final look = Look(
          app.theme,
          frostOpacity: app.theme.frosted && window.frosted ? app.frostOpacity : null,
        );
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
            home: Shell(app: app, window: window),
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
