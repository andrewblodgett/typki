/// The Typst editor: an [EditableText] with syntax colors, editing keys that
/// know Typst (closing brackets, indenting, moving lines), and completion of
/// functions, symbols and the header's definitions.
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/typst_syntax/catalog.dart';
import '../../core/typst_syntax/completion.dart';
import '../../core/typst_syntax/editing.dart' as editing;
import '../../core/typst_syntax/lexer.dart';
import '../keys.dart';
import '../look.dart';
import '../widgets.dart';
import 'typst_controller.dart';

const autoclosingCharacters = {'(', ')', '[', ']', '{', '}', r'$', '"', '*', '_'};
const completionTriggers = {'#', '.'};
const completionVisibleItems = 10;
const completionWidth = 360.0;
const completionRowHeight = 28.0;

/// What a key does in the editor. Each runs on the text and selection.
typedef EditorCommand = void Function(TypstController controller);

void _lineCommand(TypstController controller, editing.Edit? Function(String, int, int) command) {
  final (start, end) = controller.selectedRange;
  final edit = command(controller.text, start, end);
  if (edit != null) controller.applyEdit(edit);
}

final editorCommands = <SingleActivator, EditorCommand>{
  const SingleActivator(LogicalKeyboardKey.slash, control: true): (controller) =>
      _lineCommand(controller, editing.toggleLineComment),
  const SingleActivator(LogicalKeyboardKey.keyK, control: true, shift: true): (controller) =>
      _lineCommand(controller, editing.deleteLines),
  const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true): (controller) => _lineCommand(
    controller,
    (text, start, end) => editing.moveLines(text, start, end, upward: true),
  ),
  const SingleActivator(LogicalKeyboardKey.arrowDown, alt: true): (controller) => _lineCommand(
    controller,
    (text, start, end) => editing.moveLines(text, start, end, upward: false),
  ),
  const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true, shift: true): (controller) =>
      _lineCommand(
        controller,
        (text, start, end) => editing.duplicateLines(text, start, end, upward: true),
      ),
  const SingleActivator(LogicalKeyboardKey.arrowDown, alt: true, shift: true): (controller) =>
      _lineCommand(
        controller,
        (text, start, end) => editing.duplicateLines(text, start, end, upward: false),
      ),
  const SingleActivator(LogicalKeyboardKey.bracketRight, control: true): (controller) =>
      _lineCommand(controller, editing.indentLines),
  const SingleActivator(LogicalKeyboardKey.bracketLeft, control: true): (controller) =>
      _lineCommand(controller, editing.outdentLines),
  const SingleActivator(LogicalKeyboardKey.keyL, control: true): (controller) {
    final (start, end) = controller.selectedRange;
    final (lineStart, lineEnd) = editing.selectLines(controller.text, start, end);
    controller.select(lineStart, lineEnd);
  },
  const SingleActivator(LogicalKeyboardKey.enter, control: true, shift: true): (controller) =>
      controller.applyEdit(
        editing.insertLineAbove(controller.text, controller.value.selection.extentOffset),
      ),
  const SingleActivator(LogicalKeyboardKey.home): (controller) => controller.select(
    editing.smartHome(controller.text, controller.value.selection.extentOffset),
  ),
  const SingleActivator(LogicalKeyboardKey.home, shift: true): (controller) => controller.select(
    controller.value.selection.baseOffset,
    editing.smartHome(controller.text, controller.value.selection.extentOffset),
  ),
};

const _explicitCompletion = SingleActivator(LogicalKeyboardKey.space, control: true);
const _redo = SingleActivator(LogicalKeyboardKey.keyY, control: true);

class TypstEditor extends StatefulWidget {
  const TypstEditor({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.catalog,
    this.header,
    this.reservedKeys = const {},
  });

  final TypstController controller;
  final FocusNode focusNode;

  /// Typst's functions and symbols, for completion.
  final Catalog Function() catalog;

  /// The header, whose definitions completion offers too. The editor's own
  /// text when null, as for the header itself.
  final String Function()? header;

  /// The app's shortcuts, which the editor leaves alone.
  final Set<SingleActivator> reservedKeys;

  @override
  State<TypstEditor> createState() => TypstEditorState();
}

class TypstEditorState extends State<TypstEditor> {
  final _editable = GlobalKey<EditableTextState>();
  final _popup = OverlayPortalController();
  final _completionScroll = ScrollController();
  CompletionResult? _completion;
  int _highlighted = 0;
  String _lastText = '';

  TypstController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _lastText = _controller.text;
    widget.focusNode.onKeyEvent = _onKey;
    widget.focusNode.addListener(_onFocusChange);
    _controller.addListener(_onValueChanged);
  }

  @override
  void didUpdateWidget(TypstEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onValueChanged);
      _controller.addListener(_onValueChanged);
      _lastText = _controller.text;
    }
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode
        ..onKeyEvent = null
        ..removeListener(_onFocusChange);
      widget.focusNode
        ..onKeyEvent = _onKey
        ..addListener(_onFocusChange);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onValueChanged);
    widget.focusNode
      ..onKeyEvent = null
      ..removeListener(_onFocusChange);
    _completionScroll.dispose();
    super.dispose();
  }

  bool get completionVisible => _completion != null;

  /// The labels completion offers now, for tests.
  List<String> get completionLabels => [
    for (final item in _completion?.items ?? const <Completion>[]) item.label,
  ];

  void _onFocusChange() {
    if (!widget.focusNode.hasFocus) _hideCompletion();
  }

  /// Typing a word character, `#` or `.` asks for completions; deleting
  /// refreshes an open list; anything else closes it.
  void _onValueChanged() {
    final text = _controller.text;
    if (text == _lastText) {
      if (completionVisible && !_caretStillInCompletion()) _hideCompletion();
      return;
    }
    final previous = _lastText;
    _lastText = text;
    final caret = _controller.value.selection.extentOffset;
    final typedOne = text.length == previous.length + 1 && caret > 0 && caret <= text.length;
    final typed = typedOne ? text[caret - 1] : '';
    final isWord = RegExp(r'^[\p{L}\p{N}_-]$', unicode: true).hasMatch(typed);
    final deleted = text.length < previous.length;
    if (isWord || completionTriggers.contains(typed) || (deleted && completionVisible)) {
      _updateCompletion(explicit: false);
    } else {
      _hideCompletion();
    }
  }

  bool _caretStillInCompletion() {
    final completion = _completion;
    final selection = _controller.value.selection;
    return completion != null &&
        selection.isCollapsed &&
        selection.extentOffset >= completion.replaceStart &&
        selection.extentOffset <= completion.replaceEnd;
  }

  void _updateCompletion({required bool explicit}) {
    final selection = _controller.value.selection;
    if (!selection.isValid || !selection.isCollapsed) return _hideCompletion();
    final result = complete(
      _controller.text,
      selection.extentOffset,
      widget.catalog(),
      header: widget.header?.call() ?? _controller.text,
      explicit: explicit,
    );
    if (result == null || result.items.isEmpty) return _hideCompletion();
    setState(() {
      _completion = result;
      _highlighted = 0;
    });
    _popup.show();
    if (_completionScroll.hasClients) _completionScroll.jumpTo(0);
  }

  void _hideCompletion() {
    if (_completion == null) return;
    setState(() => _completion = null);
    _popup.hide();
  }

  void _accept(Completion item) {
    final completion = _completion!;
    _hideCompletion();
    final target = completion.replaceStart + item.cursorOffset;
    _controller.value = TextEditingValue(
      text: _controller.text.replaceRange(
        completion.replaceStart,
        completion.replaceEnd,
        item.insert,
      ),
      selection: TextSelection.collapsed(offset: target),
    );
    _lastText = _controller.text;
  }

  void _moveHighlight(int by) {
    final count = _completion!.items.length;
    setState(() => _highlighted = (_highlighted + by) % count);
    if (_completionScroll.hasClients) {
      final top = _highlighted * completionRowHeight;
      final viewport = _completionScroll.position.viewportDimension;
      final offset = _completionScroll.offset;
      if (top < offset) {
        _completionScroll.jumpTo(top);
      } else if (top + completionRowHeight > offset + viewport) {
        _completionScroll.jumpTo(top + completionRowHeight - viewport);
      }
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (completionVisible) {
      final handled = _onCompletionKey(event);
      if (handled) return KeyEventResult.handled;
    }
    if (widget.reservedKeys.any((keys) => pressed(keys, event))) {
      _hideCompletion();
      return KeyEventResult.ignored;
    }
    if (pressed(_explicitCompletion, event)) {
      _updateCompletion(explicit: true);
      return KeyEventResult.handled;
    }
    if (pressed(_redo, event)) {
      final context = _editable.currentContext;
      if (context != null) {
        Actions.maybeInvoke(context, const RedoTextIntent(SelectionChangedCause.keyboard));
      }
      return KeyEventResult.handled;
    }
    for (final MapEntry(key: keys, value: command) in editorCommands.entries) {
      if (pressed(keys, event)) {
        _hideCompletion();
        command(_controller);
        return KeyEventResult.handled;
      }
    }
    return _onEditingKey(event) ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  bool _onCompletionKey(KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed || keyboard.isAltPressed) return false;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        _moveHighlight(1);
      case LogicalKeyboardKey.arrowUp:
        _moveHighlight(-1);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter || LogicalKeyboardKey.tab:
        _accept(_completion!.items[_highlighted]);
      case LogicalKeyboardKey.escape:
        _hideCompletion();
      default:
        return false;
    }
    return true;
  }

  /// Tab, Shift+Tab, Return, Backspace and the characters that come in
  /// pairs, as Typst wants them. False leaves the key to [EditableText].
  bool _onEditingKey(KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    final plain = !keyboard.isControlPressed && !keyboard.isAltPressed && !keyboard.isMetaPressed;
    if (!plain) return false;
    final text = _controller.text;
    final (start, end) = _controller.selectedRange;
    final shift = keyboard.isShiftPressed;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.tab when !shift:
        if (text.substring(start, end).contains('\n')) {
          _controller.applyEdit(editing.indentLines(text, start, end));
        } else if (!_controller.selectPlaceholder(forward: true)) {
          _controller.applyEdit(
            editing.Edit(
              start,
              end,
              editing.indent,
              start + editing.indent.length,
              start + editing.indent.length,
            ),
          );
        }
        return true;
      case LogicalKeyboardKey.tab:
        if (!_controller.selectPlaceholder(forward: false)) {
          _controller.applyEdit(editing.outdentLines(text, start, end));
        }
        return true;
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        _controller.applyEdit(editing.insertNewline(text, start, end));
        return true;
      case LogicalKeyboardKey.backspace when !shift:
        final edit = editing.deleteBackward(text, start, end);
        if (edit == null) return false;
        _controller.applyEdit(edit);
        return true;
    }
    final character = event.character;
    if (character == null || !autoclosingCharacters.contains(character)) return false;
    final edit = editing.typeCharacter(text, start, end, character, lex(text).modeAt(start));
    if (edit == null) return false;
    _controller.applyEdit(edit);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return OverlayPortal(
      controller: _popup,
      overlayChildBuilder: _buildCompletion,
      child: Panel(
        focus: widget.focusNode,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: PlainField(
          controller: _controller,
          focusNode: widget.focusNode,
          style: look.code,
          expands: true,
          editableKey: _editable,
        ),
      ),
    );
  }

  Widget _buildCompletion(BuildContext context) {
    final completion = _completion;
    final editable = _editable.currentState;
    if (completion == null || editable == null) return const SizedBox.shrink();
    final render = editable.renderEditable;
    final caret = render.getLocalRectForCaret(TextPosition(offset: completion.replaceStart));
    final below = render.localToGlobal(caret.bottomLeft + const Offset(0, 4));
    final look = Look.of(context);
    final theme = look.theme;
    final items = completion.items;
    return CustomSingleChildLayout(
      delegate: PlaceAt(below),
      child: Container(
        width: completionWidth,
        height: completionRowHeight * items.length.clamp(1, completionVisibleItems) + 10,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: theme.raised,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: theme.border),
          boxShadow: const [
            BoxShadow(color: Color(0x33000000), blurRadius: 16, offset: Offset(0, 4)),
          ],
        ),
        child: ListView.builder(
          controller: _completionScroll,
          itemExtent: completionRowHeight,
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            final glyph = item.detail.length <= 2;
            return GestureDetector(
              onTap: () => _accept(item),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: index == _highlighted ? theme.selection : null,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(item.label, style: look.code, overflow: TextOverflow.ellipsis),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        item.detail,
                        overflow: TextOverflow.ellipsis,
                        style: glyph ? look.code : look.code.copyWith(color: theme.muted),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
