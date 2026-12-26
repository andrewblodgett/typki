/// The widgets that are Typki's own, beside cosmic_kit's: captions, fields that
/// suggest as you type, and panes with a gap to drag.
library;

import 'dart:math' as math;

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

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
          child: Text(text, style: Look.of(context).type.heading),
        ),
        const Spacer(),
        ...trailing,
      ],
    ),
  );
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
