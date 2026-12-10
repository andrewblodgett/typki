/// Small building blocks every page uses: clickable things, buttons, text
/// fields, panels, menus and the scrollbar. They are drawn from Flutter's
/// widgets layer in Typki's own look rather than taken from Material, as in
/// the journal app.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'look.dart';

const _transparent = Color(0x00000000);

/// Gives [builder] whether the pointer is over it or it has keyboard focus,
/// and runs [onTap] on a click, Enter or Space.
class Clickable extends StatefulWidget {
  const Clickable({
    super.key,
    required this.onTap,
    required this.builder,
    this.onDoubleTap,
    this.onSecondaryTap,
    this.focusNode,
    this.canFocus = true,
  });

  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;

  /// A right click, given where it was on the screen.
  final void Function(Offset globalPosition)? onSecondaryTap;
  final Widget Function(BuildContext context, bool hovered, bool focused) builder;
  final FocusNode? focusNode;

  /// False for things the mouse uses but Tab skips, like the save button.
  final bool canFocus;

  @override
  State<Clickable> createState() => _ClickableState();
}

class _ClickableState extends State<Clickable> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final secondary = widget.onSecondaryTap;
    return FocusableActionDetector(
      enabled: enabled && widget.canFocus,
      focusNode: widget.focusNode,
      mouseCursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onShowHoverHighlight: (on) => setState(() => _hovered = on),
      onShowFocusHighlight: (on) => setState(() => _focused = on),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap?.call()),
      },
      child: GestureDetector(
        onTap: widget.onTap,
        onDoubleTap: widget.onDoubleTap,
        onSecondaryTapUp: secondary == null ? null : (details) => secondary(details.globalPosition),
        behavior: HitTestBehavior.opaque,
        child: widget.builder(context, _hovered && enabled, _focused),
      ),
    );
  }
}

enum ButtonKind {
  /// Filled with the accent color: the one main action on a page.
  primary,

  /// A raised button.
  normal,

  /// Text only, muted until hovered.
  flat,
}

class Button extends StatelessWidget {
  const Button(
    this.label, {
    super.key,
    required this.onTap,
    this.kind = ButtonKind.normal,
    this.color,
    this.canFocus = true,
  });

  final String label;
  final VoidCallback? onTap;
  final ButtonKind kind;

  /// The text color of a flat button, instead of muted.
  final Color? color;
  final bool canFocus;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final theme = look.theme;
    return Clickable(
      onTap: onTap,
      canFocus: canFocus,
      builder: (context, hovered, focused) {
        final (fill, text) = switch (kind) {
          ButtonKind.primary => (hovered ? theme.text : theme.accent, theme.chrome),
          ButtonKind.normal => (hovered ? theme.border : theme.raised, theme.text),
          ButtonKind.flat => (_transparent, hovered ? theme.text : (color ?? theme.muted)),
        };
        return Container(
          padding: EdgeInsets.symmetric(
            horizontal: kind == ButtonKind.flat ? 6 : (kind == ButtonKind.primary ? 20 : 16),
            vertical: kind == ButtonKind.flat ? 4 : 8,
          ),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: focused ? theme.accent : _transparent),
          ),
          child: Opacity(
            opacity: onTap == null ? 0.5 : 1,
            child: Text(
              label,
              style: look.ui.copyWith(
                color: text,
                fontWeight: kind == ButtonKind.primary ? FontWeight.w600 : null,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A rounded panel in the panel color, ringed in the accent color while
/// [focus] (if given) has focus.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.focus, this.padding = EdgeInsets.zero});

  final Widget child;
  final FocusNode? focus;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    Widget box(bool focused) => Container(
      padding: padding,
      decoration: BoxDecoration(
        color: look.surface,
        borderRadius: BorderRadius.circular(panelRadius),
        border: Border.all(color: focused ? look.theme.accent : look.surface),
      ),
      child: child,
    );
    final node = focus;
    if (node == null) return box(false);
    return ListenableBuilder(listenable: node, builder: (context, _) => box(node.hasFocus));
  }
}

/// A caption above a part of a page, like "Front" or "Preview", with
/// [trailing] widgets at its right.
class Caption extends StatelessWidget {
  const Caption(this.text, {super.key, this.trailing = const []});

  static const height = 30.0;

  final String text;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Row(
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2),
          child: Text(text, style: Look.of(context).caption),
        ),
        const Spacer(),
        ...trailing,
      ],
    ),
  );
}

/// Text input: Flutter's EditableText with the mouse and keyboard selection a
/// desktop expects (click, drag, double-click a word, shift-click), a hint,
/// and a right-click menu.
class PlainField extends StatefulWidget {
  const PlainField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.style,
    this.hint,
    this.maxLines = 1,
    this.expands = false,
    this.onChanged,
    this.onSubmitted,
    this.editableKey,
    this.scrollController,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final TextStyle style;
  final String? hint;

  /// Null grows with the text.
  final int? maxLines;

  /// Fill the height given, scrolling within it.
  final bool expands;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// For a parent that needs the laid-out text, say to place a popup at the
  /// caret.
  final GlobalKey<EditableTextState>? editableKey;
  final ScrollController? scrollController;

  @override
  State<PlainField> createState() => _PlainFieldState();
}

class _PlainFieldState extends State<PlainField>
    implements TextSelectionGestureDetectorBuilderDelegate {
  late final _editable = widget.editableKey ?? GlobalKey<EditableTextState>();
  late final _gestures = TextSelectionGestureDetectorBuilder(delegate: this);

  @override
  GlobalKey<EditableTextState> get editableTextKey => _editable;

  @override
  bool get forcePressEnabled => false;

  @override
  bool get selectionEnabled => true;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final hint = widget.hint;
    final editable = EditableText(
      key: _editable,
      controller: widget.controller,
      focusNode: widget.focusNode,
      style: widget.style,
      cursorColor: look.theme.accent,
      backgroundCursorColor: look.theme.muted,
      selectionColor: look.theme.selection,
      cursorWidth: 1.5,
      maxLines: widget.expands ? null : widget.maxLines,
      expands: widget.expands,
      keyboardType: widget.maxLines == 1 ? TextInputType.text : TextInputType.multiline,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      scrollController: widget.scrollController,
      rendererIgnoresPointer: true,
      selectionControls: _noHandles,
      contextMenuBuilder: (context, state) => _ContextMenu(state: state),
    );
    return MouseRegion(
      cursor: SystemMouseCursors.text,
      child: _gestures.buildGestureDetector(
        behavior: HitTestBehavior.translucent,
        child: hint == null
            ? editable
            : Stack(
                children: [
                  ListenableBuilder(
                    listenable: widget.controller,
                    builder: (context, _) => widget.controller.text.isEmpty
                        ? Text(hint, style: widget.style.copyWith(color: look.theme.muted))
                        : const SizedBox.shrink(),
                  ),
                  editable,
                ],
              ),
      ),
    );
  }
}

final _noHandles = _NoHandles();

// TextSelectionHandleControls makes EditableText build its menu with
// contextMenuBuilder; plain EmptyTextSelectionControls would build its own,
// empty one.
class _NoHandles extends EmptyTextSelectionControls with TextSelectionHandleControls {}

/// A one-line [PlainField] in a [Panel].
class BoxedField extends StatelessWidget {
  const BoxedField({
    super.key,
    required this.controller,
    required this.focusNode,
    this.hint,
    this.onChanged,
    this.onSubmitted,
    this.editableKey,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String? hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final GlobalKey<EditableTextState>? editableKey;

  @override
  Widget build(BuildContext context) => Panel(
    focus: focusNode,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    child: PlainField(
      controller: controller,
      focusNode: focusNode,
      style: Look.of(context).ui,
      hint: hint,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      editableKey: editableKey,
    ),
  );
}

/// Cut, copy, paste and select all, at the pointer.
class _ContextMenu extends StatelessWidget {
  const _ContextMenu({required this.state});

  final EditableTextState state;

  static const _labels = {
    ContextMenuButtonType.cut: 'Cut',
    ContextMenuButtonType.copy: 'Copy',
    ContextMenuButtonType.paste: 'Paste',
    ContextMenuButtonType.selectAll: 'Select all',
  };

  @override
  Widget build(BuildContext context) {
    final edits = [
      for (final item in state.contextMenuButtonItems)
        if (_labels[item.type] case final label?) MenuItem(label, item.onPressed),
    ];
    return CustomSingleChildLayout(
      delegate: PlaceAt(state.contextMenuAnchors.primaryAnchor),
      child: MenuPanel(groups: [edits]),
    );
  }
}

/// One choice in a [MenuPanel]. With no [onTap] it is a note, shown faintly;
/// a [checked] one has a mark beside it.
class MenuItem {
  const MenuItem(this.label, this.onTap, {this.detail, this.checked = false});

  final String label;
  final VoidCallback? onTap;

  /// Shown at the right, like a shortcut.
  final String? detail;
  final bool checked;
}

/// Choices in a raised panel, a rule between the groups. [highlighted] is the
/// choice the arrow keys are on, counting through all the groups.
class MenuPanel extends StatelessWidget {
  const MenuPanel({
    super.key,
    required this.groups,
    this.highlighted,
    this.minWidth = 180,
    this.maxWidth = 360,
  });

  final List<List<MenuItem>> groups;
  final int? highlighted;
  final double minWidth;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final theme = look.theme;
    final rows = <Widget>[];
    var index = 0;
    for (final group in groups.where((group) => group.isNotEmpty)) {
      if (rows.isNotEmpty) {
        rows.add(
          Container(
            height: 1,
            margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 8),
            color: theme.border,
          ),
        );
      }
      for (final item in group) {
        final lit = index++ == highlighted;
        rows.add(
          Clickable(
            onTap: item.onTap,
            canFocus: false,
            builder: (context, hovered, focused) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: lit || hovered ? theme.selection : null,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 18,
                    child: Text(
                      item.checked ? '✓' : '',
                      style: look.ui.copyWith(color: theme.accent),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      item.label,
                      overflow: TextOverflow.ellipsis,
                      style: item.onTap == null ? look.muted : look.ui,
                    ),
                  ),
                  if (item.detail case final detail?)
                    Padding(
                      padding: const EdgeInsets.only(left: 24),
                      child: Text(detail, style: look.muted),
                    ),
                ],
              ),
            ),
          ),
        );
      }
    }
    return ConstrainedBox(
      constraints: BoxConstraints(minWidth: minWidth, maxWidth: maxWidth),
      child: IntrinsicWidth(
        child: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: theme.raised,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: theme.border),
            boxShadow: const [
              BoxShadow(color: Color(0x33000000), blurRadius: 16, offset: Offset(0, 4)),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: rows,
          ),
        ),
      ),
    );
  }
}

/// Lays its child out at [point], moved left or up as far as it must be to
/// stay inside.
class PlaceAt extends SingleChildLayoutDelegate {
  PlaceAt(this.point);

  final Offset point;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
    math.max(0, math.min(point.dx, size.width - childSize.width - 8)),
    math.max(0, math.min(point.dy, size.height - childSize.height - 8)),
  );

  @override
  bool shouldRelayout(PlaceAt oldDelegate) => point != oldDelegate.point;
}

/// Opens a menu at [globalPosition], closed by a choice, a click outside it
/// or Escape. Up and Down move through the choices and Return takes one.
/// Each choice closes the menu before it runs.
Future<void> showMenuAt(
  BuildContext context,
  Offset globalPosition,
  List<List<MenuItem>> groups, {
  int? highlighted,
}) {
  final look = Look.of(context);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close menu',
    barrierColor: _transparent,
    transitionDuration: Duration.zero,
    pageBuilder: (dialogContext, _, _) => LookScope(
      look: look,
      child: _KeyboardMenu(
        position: globalPosition,
        groups: groups,
        highlighted: highlighted,
        close: () => Navigator.of(dialogContext).pop(),
      ),
    ),
  );
}

class _KeyboardMenu extends StatefulWidget {
  const _KeyboardMenu({
    required this.position,
    required this.groups,
    required this.close,
    this.highlighted,
  });

  final Offset position;
  final List<List<MenuItem>> groups;
  final VoidCallback close;
  final int? highlighted;

  @override
  State<_KeyboardMenu> createState() => _KeyboardMenuState();
}

class _KeyboardMenuState extends State<_KeyboardMenu> {
  late final _items = [for (final group in widget.groups) ...group];
  late int? _highlighted = widget.highlighted;

  void _choose(MenuItem item) {
    widget.close();
    item.onTap?.call();
  }

  void _move(int by) {
    final choosable = [
      for (final (index, item) in _items.indexed)
        if (item.onTap != null) index,
    ];
    if (choosable.isEmpty) return;
    final at = choosable.indexOf(_highlighted ?? -1);
    final next = at < 0 ? (by > 0 ? 0 : choosable.length - 1) : (at + by) % choosable.length;
    setState(() => _highlighted = choosable[next]);
  }

  @override
  Widget build(BuildContext context) {
    final closing = [
      for (final group in widget.groups)
        [
          for (final item in group)
            MenuItem(
              item.label,
              item.onTap == null ? null : () => _choose(item),
              detail: item.detail,
              checked: item.checked,
            ),
        ],
    ];
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): widget.close,
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => _move(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => _move(-1),
        const SingleActivator(LogicalKeyboardKey.enter): () {
          if (_highlighted case final index?) _choose(_items[index]);
        },
      },
      child: Focus(
        autofocus: true,
        child: CustomSingleChildLayout(
          delegate: PlaceAt(widget.position),
          child: MenuPanel(groups: closing, highlighted: _highlighted),
        ),
      ),
    );
  }
}

/// Where to open a menu below [context]'s widget, in global coordinates.
Offset belowWidget(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(box.size.bottomLeft(const Offset(0, 4)));
}

/// Asks a question with a few answers, like "Delete this card?"; resolves
/// to the chosen answer's index, or null when dismissed.
Future<int?> ask(
  BuildContext context, {
  required String title,
  required String detail,
  required List<String> answers,
  int defaultAnswer = 0,
}) {
  final look = Look.of(context);
  return showGeneralDialog<int>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Cancel',
    barrierColor: const Color(0x66000000),
    transitionDuration: Duration.zero,
    pageBuilder: (dialogContext, _, _) => LookScope(
      look: look,
      child: _ClosesOnEscape(
        onEscape: () => Navigator.of(dialogContext).pop(),
        child: Center(
          child: Container(
            width: 380,
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: look.theme.raised,
              borderRadius: BorderRadius.circular(panelRadius),
              border: Border.all(color: look.theme.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: look.ui.copyWith(fontSize: 16, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Text(detail, style: look.muted),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    for (final (index, answer) in answers.indexed)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Focus(
                          autofocus: index == defaultAnswer,
                          skipTraversal: true,
                          child: Button(
                            answer,
                            kind: index == defaultAnswer ? ButtonKind.primary : ButtonKind.normal,
                            onTap: () => Navigator.of(dialogContext).pop(index),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _ClosesOnEscape extends StatelessWidget {
  const _ClosesOnEscape({required this.onEscape, required this.child});

  final VoidCallback onEscape;
  final Widget child;

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {const SingleActivator(LogicalKeyboardKey.escape): onEscape},
    child: Focus(autofocus: true, child: child),
  );
}

/// Thin scrollbars in the theme's colors, and no drag-to-scroll with a mouse
/// (a desktop selects text by dragging).
class TypkiScrollBehavior extends ScrollBehavior {
  const TypkiScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {PointerDeviceKind.touch, PointerDeviceKind.trackpad};

  @override
  Widget buildScrollbar(BuildContext context, Widget child, ScrollableDetails details) {
    if (details.direction == AxisDirection.left || details.direction == AxisDirection.right) {
      return child;
    }
    return RawScrollbar(
      controller: details.controller,
      thumbColor: Look.of(context).theme.border,
      radius: const Radius.circular(3),
      thickness: 6,
      minThumbLength: 32,
      crossAxisMargin: 2,
      child: child,
    );
  }
}

/// Shows [message] in a small raised box under the pointer's widget while
/// the pointer rests on it.
class HoverTip extends StatefulWidget {
  const HoverTip({super.key, required this.message, required this.child});

  static const delay = Duration(milliseconds: 500);

  final String message;
  final Widget child;

  @override
  State<HoverTip> createState() => _HoverTipState();
}

class _HoverTipState extends State<HoverTip> {
  final _portal = OverlayPortalController();
  final _link = LayerLink();
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _enter() {
    if (widget.message.isEmpty) return;
    _timer?.cancel();
    _timer = Timer(HoverTip.delay, () {
      if (mounted) _portal.show();
    });
  }

  void _exit() {
    _timer?.cancel();
    _portal.hide();
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return MouseRegion(
      onEnter: (_) => _enter(),
      onExit: (_) => _exit(),
      child: CompositedTransformTarget(
        link: _link,
        child: OverlayPortal(
          controller: _portal,
          overlayChildBuilder: (context) => CompositedTransformFollower(
            link: _link,
            targetAnchor: Alignment.bottomLeft,
            offset: const Offset(0, 6),
            child: Align(
              alignment: Alignment.topLeft,
              child: IgnorePointer(
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 520),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    color: look.theme.raised,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: look.theme.border),
                  ),
                  child: Text(widget.message, style: look.ui),
                ),
              ),
            ),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

/// A one-line field that offers choices as you type, like the deck or a tag:
/// a list under the field, Up and Down to move through it, Return or Tab to
/// take one, Escape to close it.
class SuggestionField extends StatefulWidget {
  const SuggestionField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.suggestions,
    required this.onChosen,
    this.hint,
    this.showOnFocus = false,
  });

  final TextEditingController controller;
  final FocusNode focusNode;

  /// The choices for the field's text and caret as they are now.
  final List<String> Function(TextEditingValue value) suggestions;

  /// Puts a choice into the field.
  final void Function(String choice) onChosen;
  final String? hint;

  /// Whether clicking into the field lists the choices before any typing, as
  /// the deck field does.
  final bool showOnFocus;

  @override
  State<SuggestionField> createState() => SuggestionFieldState();
}

class SuggestionFieldState extends State<SuggestionField> {
  static const maxShown = 8;

  final _portal = OverlayPortalController();
  final _link = LayerLink();
  List<String> _shown = const [];
  int _highlighted = 0;
  String _lastText = '';

  /// The choices on show now, for tests.
  List<String> get shown => _portal.isShowing ? _shown : const [];

  @override
  void initState() {
    super.initState();
    _lastText = widget.controller.text;
    widget.controller.addListener(_onChanged);
    widget.focusNode
      ..addListener(_onFocus)
      ..onKeyEvent = _onKey;
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    widget.focusNode
      ..removeListener(_onFocus)
      ..onKeyEvent = null;
    super.dispose();
  }

  void _onFocus() {
    if (!widget.focusNode.hasFocus) {
      _hide();
    } else if (widget.showOnFocus) {
      _refresh(all: true);
    }
  }

  void _onChanged() {
    final text = widget.controller.text;
    if (text == _lastText) return;
    _lastText = text;
    if (widget.focusNode.hasFocus) _refresh();
  }

  /// Shows the choices for the current text, or with [all] every choice.
  void _refresh({bool all = false}) {
    final value = all ? TextEditingValue.empty : widget.controller.value;
    final choices = widget.suggestions(value).take(maxShown).toList();
    if (choices.isEmpty) return _hide();
    setState(() {
      _shown = choices;
      _highlighted = 0;
    });
    _portal.show();
  }

  void _hide() {
    if (_portal.isShowing) _portal.hide();
  }

  void _choose(String choice) {
    _hide();
    widget.onChosen(choice);
    _lastText = widget.controller.text;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || !_portal.isShowing) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        setState(() => _highlighted = (_highlighted + 1) % _shown.length);
      case LogicalKeyboardKey.arrowUp:
        setState(() => _highlighted = (_highlighted - 1) % _shown.length);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.tab:
        _choose(_shown[_highlighted]);
      case LogicalKeyboardKey.escape:
        _hide();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => CompositedTransformTarget(
    link: _link,
    child: OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (context) => CompositedTransformFollower(
        link: _link,
        targetAnchor: Alignment.bottomLeft,
        offset: const Offset(0, 4),
        child: Align(
          alignment: Alignment.topLeft,
          child: MenuPanel(
            groups: [
              [for (final choice in _shown) MenuItem(choice, () => _choose(choice))],
            ],
            highlighted: _highlighted,
          ),
        ),
      ),
      child: GestureDetector(
        onTap: widget.showOnFocus ? () => _refresh(all: true) : null,
        child: BoxedField(
          controller: widget.controller,
          focusNode: widget.focusNode,
          hint: widget.hint,
        ),
      ),
    ),
  );
}

/// Two panes side by side with a gap between them that can be dragged.
class SplitPanes extends StatefulWidget {
  const SplitPanes({super.key, required this.left, required this.right});

  static const gap = 16.0;
  static const minPane = 200.0;

  final Widget left;
  final Widget right;

  @override
  State<SplitPanes> createState() => _SplitState();
}

class _SplitState extends State<SplitPanes> {
  double _fraction = 0.5;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth - SplitPanes.gap;
      final double leftWidth = (width * _fraction).clamp(
        math.min(SplitPanes.minPane, width / 2),
        math.max(width - SplitPanes.minPane, width / 2),
      );
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: leftWidth, child: widget.left),
          MouseRegion(
            cursor: SystemMouseCursors.resizeColumn,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragUpdate: (details) => setState(
                () => _fraction = ((leftWidth + details.delta.dx) / width).clamp(0.0, 1.0),
              ),
              child: const SizedBox(width: SplitPanes.gap),
            ),
          ),
          Expanded(child: widget.right),
        ],
      );
    },
  );
}

/// A horizontal slider for a value between [min] and [max]: drag or click the
/// track, or use Left and Right (by [step]) while it has focus.
class ValueSlider extends StatefulWidget {
  const ValueSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.onChanged,
    this.autofocus = false,
  });

  final double value;
  final double min;
  final double max;
  final double step;
  final ValueChanged<double> onChanged;
  final bool autofocus;

  static const height = 24.0;
  static const thumbRadius = 7.0;

  @override
  State<ValueSlider> createState() => _ValueSliderState();
}

class _ValueSliderState extends State<ValueSlider> {
  bool _focused = false;

  double get _fraction => (widget.value - widget.min) / (widget.max - widget.min);

  void _setFromPosition(double dx, double width) {
    final track = width - 2 * ValueSlider.thumbRadius;
    final fraction = ((dx - ValueSlider.thumbRadius) / track).clamp(0.0, 1.0);
    _set(widget.min + fraction * (widget.max - widget.min));
  }

  void _set(double value) {
    final stepped = (value / widget.step).round() * widget.step;
    final clamped = stepped.clamp(widget.min, widget.max).toDouble();
    if (clamped != widget.value) widget.onChanged(clamped);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final direction = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      _ => 0,
    };
    if (direction == 0) return KeyEventResult.ignored;
    _set(widget.value + direction * widget.step);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Look.of(context).theme;
    return Focus(
      autofocus: widget.autofocus,
      onKeyEvent: _onKey,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) => _setFromPosition(details.localPosition.dx, width),
              onHorizontalDragUpdate: (details) =>
                  _setFromPosition(details.localPosition.dx, width),
              child: CustomPaint(
                size: Size(width, ValueSlider.height),
                painter: _SliderPainter(
                  fraction: _fraction,
                  track: theme.border,
                  filled: theme.accent,
                  thumb: _focused ? theme.text : theme.accent,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SliderPainter extends CustomPainter {
  _SliderPainter({
    required this.fraction,
    required this.track,
    required this.filled,
    required this.thumb,
  });

  final double fraction;
  final Color track;
  final Color filled;
  final Color thumb;

  @override
  void paint(Canvas canvas, Size size) {
    const radius = ValueSlider.thumbRadius;
    final y = size.height / 2;
    final x = radius + fraction * (size.width - 2 * radius);
    final line = Paint()
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(Offset(radius, y), Offset(size.width - radius, y), line..color = track)
      ..drawLine(Offset(radius, y), Offset(x, y), line..color = filled)
      ..drawCircle(Offset(x, y), radius, Paint()..color = thumb);
  }

  @override
  bool shouldRepaint(_SliderPainter old) =>
      old.fraction != fraction || old.track != track || old.filled != filled || old.thumb != thumb;
}
