/// The window's contents, in its frame: the top bar (tabs, menu and window
/// buttons, and the place to drag the window by), the current page (or the
/// setup page), and the status bar. The app's keyboard shortcuts are caught
/// here.
library;

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/library/shortcut_settings.dart';
import 'app_state.dart';
import 'browse_page.dart';
import 'capture_page.dart';
import 'global_page.dart';
import 'keys.dart';
import 'settings_page.dart';
import 'setup_page.dart';

const _quit = SingleActivator(LogicalKeyboardKey.keyQ, control: true);
const _settings = SingleActivator(LogicalKeyboardKey.comma, control: true);

/// The actions shortcuts and the menu run, by their key in settings.toml.
Map<String, void Function()> shortcutHandlers(AppState app, BuildContext context) => {
  'new_card': app.newCard,
  'focus_back': () => _onCapture(app, app.capture.backFocus.requestFocus),
  'focus_front': () => _onCapture(app, app.capture.frontFocus.requestFocus),
  'focus_deck': () => _onCapture(app, app.capture.deckFocus.requestFocus),
  'focus_template': () => _onCapture(app, () {
    final context = app.capture.templateButtonKey.currentContext;
    if (context != null) TemplateButton.open(context, app.capture);
  }),
  'focus_tags': () => _onCapture(app, app.capture.tagsFocus.requestFocus),
  'show_capture': app.showCapture,
  'show_browse': () => app.showPage(AppPage.browse),
  'show_global': () => app.showPage(AppPage.global),
  'search': app.focusSearch,
  'toggle_phone': () => switch (app.page) {
    AppPage.global => app.global.setPhone(!app.global.phone),
    _ => app.capture.setPhone(!app.capture.phone),
  },
};

void _onCapture(AppState app, void Function() then) {
  app.showPage(AppPage.capture);
  WidgetsBinding.instance.addPostFrameCallback((_) => then());
}

/// The menu's own actions after the shortcut actions in this group.
const _viewActions = {'show_capture', 'show_browse', 'show_global', 'search', 'toggle_phone'};

/// Saves what can be saved, then closes the window. Closing the window from
/// the desktop comes here too (see main.dart).
Future<void> quit(AppState app, AppWindow window) async {
  app.flushBeforeClosing();
  await window.close();
}

class Shell extends StatelessWidget {
  const Shell({super.key, required this.app, required this.window, required this.desktop});

  final AppState app;
  final AppWindow window;
  final DesktopThemeWatcher desktop;

  /// The shortcuts as settings.toml sets them, each with its action key.
  Map<String, SingleActivator> get _activators => {
    for (final MapEntry(:key, :value) in app.shortcuts.keysByAction.entries) key: ?parseKeys(value),
  };

  @override
  Widget build(BuildContext context) {
    final activators = _activators;
    final handlers = shortcutHandlers(app, context);
    return CallbackShortcuts(
      bindings: {
        for (final MapEntry(:key, :value) in activators.entries) value: handlers[key]!,
        _quit: () => quit(app, window),
        _settings: () => app.showPage(AppPage.settings),
      },
      // A scope, so that when a field lets the keyboard go it stays within reach
      // of these keys.
      child: FocusScope(
        autofocus: true,
        child: ListenableBuilder(
          listenable: app,
          builder: (context, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _TopBar(app: app, window: window, activators: activators),
              Expanded(
                // As clear as the window's glass, but with its quiet text gray.
                child: Panel(
                  rounded: false,
                  clear: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: _page(activators)),
                      _StatusBar(app: app),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _page(Map<String, SingleActivator> activators) {
    if (app.setupVisible) return SetupPage(error: app.setupError, onDismiss: app.dismissSetup);
    final reserved = {...activators.values, _quit, _settings};
    return IndexedStack(
      index: app.page.index,
      children: [
        CapturePage(
          session: app.capture,
          reservedKeys: reserved,
          newCardKeys: switch (activators['new_card']) {
            final keys? => describeKeys(keys),
            null => '',
          },
        ),
        BrowsePage(session: app.browse, onOpen: app.openNote, onDelete: app.deleteNote),
        GlobalPage(session: app.global, reservedKeys: reserved),
        SettingsPage(app: app, desktop: desktop),
      ],
    );
  }
}

/// The tabs, the menu and the window buttons.
class _TopBar extends StatelessWidget {
  const _TopBar({required this.app, required this.window, required this.activators});

  final AppState app;
  final AppWindow window;
  final Map<String, SingleActivator> activators;

  static const _tabs = [
    (AppPage.capture, 'Capture'),
    (AppPage.browse, 'Browse'),
    (AppPage.global, 'Global'),
    (AppPage.settings, 'Settings'),
  ];

  @override
  Widget build(BuildContext context) => TitleBar(
    window: window,
    child: Padding(
      padding: const EdgeInsets.only(left: 7),
      child: Row(
        children: [
          if (!app.setupVisible)
            for (final (page, label) in _tabs)
              BarTab(
                key: ValueKey('tab-${page.name}'),
                label: label,
                selected: app.page == page,
                onTap: () => app.showPage(page),
              ),
          const Spacer(),
          if (!app.setupVisible)
            Builder(
              builder: (context) => IconButton(
                CosmicIcon.menu,
                key: const ValueKey('menu'),
                tooltip: 'Menu',
                color: TitleBarStyle.of(context).control.color,
                canFocus: false,
                onTap: () => _openMenu(context),
              ),
            ),
          SizedBox(width: Look.of(context).density.small),
          WindowButtons(window: window, onClose: () => quit(app, window)),
        ],
      ),
    ),
  );

  void _openMenu(BuildContext context) {
    final handlers = shortcutHandlers(app, context);
    MenuItem item(ShortcutAction action) => MenuItem(
      action.label,
      handlers[action.key],
      detail: switch (activators[action.key]) {
        final keys? => describeKeys(keys),
        null => null,
      },
    );
    final position = belowWidget(context);
    showMenuAt(context, position, [
      [
        for (final action in shortcutActions)
          if (!_viewActions.contains(action.key)) item(action),
      ],
      [
        for (final action in shortcutActions)
          if (_viewActions.contains(action.key)) item(action),
      ],
      [MenuItem('Settings', () => app.showPage(AppPage.settings), detail: describeKeys(_settings))],
      [MenuItem('Quit', () => quit(app, window), detail: describeKeys(_quit))],
    ]);
  }
}

class _StatusBar extends StatelessWidget {
  const _StatusBar({required this.app});

  final AppState app;

  /// Opens the drafts for review. A card being written that cannot be saved
  /// yet would be lost, so that needs a yes first.
  void _openReview(BuildContext context) => app.openReview(
    onRefused: () async {
      final answer = await ask(
        context,
        title: 'Discard this card?',
        detail:
            "The card you're writing can't be saved yet, so reviewing now "
            'throws it away.',
        answers: const ['Discard and review', 'Keep writing'],
        defaultAnswer: 1,
      );
      if (answer == 0) app.openReview(discardCurrent: true);
    },
  );

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final rejected = app.rejectedCount;
    final review = app.reviewCount;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 12, 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (review > 0)
            Button(
              review == 1 ? '1 card to review' : '$review cards to review',
              key: const ValueKey('review'),
              kind: ButtonKind.text,
              color: look.colors.accentText,
              canFocus: false,
              onTap: () => _openReview(context),
            ),
          if (rejected > 0)
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: HoverTip(
                message: 'Reopen the card to see why Anki did not take it',
                child: Button(
                  rejected == 1 ? '1 card not saved' : '$rejected cards not saved',
                  key: const ValueKey('rejected'),
                  kind: ButtonKind.text,
                  color: look.colors.error,
                  canFocus: false,
                  onTap: app.reopenRejected,
                ),
              ),
            ),
          Flexible(
            child: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Text(
                app.indicator,
                key: const ValueKey('indicator'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: look.type.text.copyWith(color: look.colors.detail),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
