/// The Settings page: how Typki looks.
library;

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/widgets.dart';

import 'app_state.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.app, required this.desktop});

  final AppState app;
  final DesktopThemeWatcher desktop;

  static const _width = 680.0;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: desktop,
    builder: (context, _) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(32, 0, 32, 48),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _width),
          child: LookSection(settings: app.look, desktop: desktop.theme, onChanged: app.changeLook),
        ),
      ),
    ),
  );
}
