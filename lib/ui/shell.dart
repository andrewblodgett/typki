/// The window's contents, in its frame: the top bar (tabs, menu and window
/// buttons, and the place to drag the window by), the current page (or the
/// setup page), and the status bar. The app's keyboard shortcuts are caught
/// here.
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/library/shortcut_settings.dart';
import '../platform/window.dart';
import 'app_state.dart';
import 'browse_page.dart';
import 'capture_page.dart';
import 'frost_strength.dart';
import 'global_page.dart';
import 'keys.dart';
import 'look.dart';
import 'setup_page.dart';
import 'themes.dart';
import 'widgets.dart';
import 'window_buttons.dart';
import 'window_frame.dart';

const _quit = SingleActivator(LogicalKeyboardKey.keyQ, control: true);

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
  const Shell({super.key, required this.app, required this.window});

  final AppState app;
  final AppWindow window;

  /// The shortcuts as settings.toml sets them, each with its action key.
  Map<String, SingleActivator> get _activators => {
    for (final MapEntry(:key, :value) in app.shortcuts.keysByAction.entries) key: ?parseKeys(value),
  };

  @override
  Widget build(BuildContext context) {
    final activators = _activators;
    final handlers = shortcutHandlers(app, context);
    final reserved = {...activators.values, _quit};
    return CallbackShortcuts(
      bindings: {
        for (final MapEntry(:key, :value) in activators.entries) value: handlers[key]!,
        _quit: () => quit(app, window),
      },
      child: Focus(
        autofocus: true,
        child: WindowFrame(
          window: window,
          child: ListenableBuilder(
            listenable: app,
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _TopBar(app: app, window: window, activators: activators),
                Expanded(
                  child: app.setupVisible
                      ? SetupPage(error: app.setupError, onDismiss: app.dismissSetup)
                      : IndexedStack(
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
                            BrowsePage(
                              session: app.browse,
                              onOpen: app.openNote,
                              onDelete: app.deleteNote,
                            ),
                            GlobalPage(session: app.global, reservedKeys: reserved),
                          ],
                        ),
                ),
                _StatusBar(app: app),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The tabs, the menu and the window buttons. Its empty parts are the
/// window's title bar: drag them to move the window, double-click them to
/// maximize it.
class _TopBar extends StatelessWidget {
  const _TopBar({required this.app, required this.window, required this.activators});

  final AppState app;
  final AppWindow window;
  final Map<String, SingleActivator> activators;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (_) => window.startMove(),
          onDoubleTap: window.toggleMaximize,
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(left: 16, right: 4, top: 4),
        child: Row(
          children: [
            if (!app.setupVisible) ..._tabs(context),
            const Spacer(),
            if (!app.setupVisible)
              Builder(
                builder: (context) => Button(
                  '☰',
                  key: const ValueKey('menu'),
                  kind: ButtonKind.flat,
                  canFocus: false,
                  onTap: () => _openMenu(context),
                ),
              ),
            const SizedBox(width: 8),
            WindowButtons(window: window, onClose: () => quit(app, window)),
          ],
        ),
      ),
    ],
  );

  List<Widget> _tabs(BuildContext context) {
    final look = Look.of(context);
    return [
      for (final (page, label) in [
        (AppPage.capture, 'Capture'),
        (AppPage.browse, 'Browse'),
        (AppPage.global, 'Global'),
      ])
        Clickable(
          key: ValueKey('tab-${page.name}'),
          canFocus: false,
          onTap: () => app.showPage(page),
          builder: (context, hovered, _) {
            final current = app.page == page;
            return Container(
              margin: const EdgeInsets.symmetric(horizontal: 10),
              padding: const EdgeInsets.only(top: 10, bottom: 8, left: 4, right: 4),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    width: 2,
                    color: current ? look.theme.accent : const Color(0x00000000),
                  ),
                ),
              ),
              child: Text(
                label,
                style: look.ui.copyWith(
                  color: current || hovered ? look.theme.text : look.theme.muted,
                ),
              ),
            );
          },
        ),
    ];
  }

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
      [
        MenuItem('Theme…', () => _openThemes(context, position)),
        if (app.theme.frosted)
          MenuItem(
            'Frost strength…',
            window.state.frostAvailable ? () => showFrostStrength(context, position, app) : null,
            detail: window.state.frostAvailable ? null : 'needs a desktop that blurs',
          ),
      ],
      [MenuItem('Quit', () => quit(app, window), detail: describeKeys(_quit))],
    ]);
  }

  void _openThemes(BuildContext context, Offset position) {
    MenuItem item(TypkiTheme theme) =>
        MenuItem(theme.name, () => app.chooseTheme(theme), checked: theme == app.theme);
    showMenuAt(context, position, [
      [
        for (final theme in themes)
          if (theme.dark) item(theme),
      ],
      [
        for (final theme in themes)
          if (!theme.dark) item(theme),
      ],
    ], highlighted: themes.indexOf(app.theme));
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
              kind: ButtonKind.flat,
              color: look.theme.accent,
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
                  kind: ButtonKind.flat,
                  color: look.theme.error,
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
                style: look.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
