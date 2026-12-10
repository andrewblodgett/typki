/// Shortcuts written as text, like `Ctrl+Shift+P` in settings.toml, turned
/// into key activators and back.
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

final _namedKeys = <String, LogicalKeyboardKey>{
  'return': LogicalKeyboardKey.enter,
  'enter': LogicalKeyboardKey.enter,
  'up': LogicalKeyboardKey.arrowUp,
  'down': LogicalKeyboardKey.arrowDown,
  'left': LogicalKeyboardKey.arrowLeft,
  'right': LogicalKeyboardKey.arrowRight,
  'home': LogicalKeyboardKey.home,
  'end': LogicalKeyboardKey.end,
  'pageup': LogicalKeyboardKey.pageUp,
  'pagedown': LogicalKeyboardKey.pageDown,
  'delete': LogicalKeyboardKey.delete,
  'backspace': LogicalKeyboardKey.backspace,
  'space': LogicalKeyboardKey.space,
  'tab': LogicalKeyboardKey.tab,
  'escape': LogicalKeyboardKey.escape,
  'esc': LogicalKeyboardKey.escape,
  '/': LogicalKeyboardKey.slash,
  '[': LogicalKeyboardKey.bracketLeft,
  ']': LogicalKeyboardKey.bracketRight,
  '.': LogicalKeyboardKey.period,
  ',': LogicalKeyboardKey.comma,
  '-': LogicalKeyboardKey.minus,
  '=': LogicalKeyboardKey.equal,
  ';': LogicalKeyboardKey.semicolon,
  "'": LogicalKeyboardKey.quote,
  '`': LogicalKeyboardKey.backquote,
  r'\': LogicalKeyboardKey.backslash,
  for (var number = 1; number <= 12; number++)
    'f$number': LogicalKeyboardKey.findKeyByKeyId(LogicalKeyboardKey.f1.keyId + number - 1)!,
};

LogicalKeyboardKey? _keyNamed(String name) {
  final lower = name.toLowerCase();
  if (_namedKeys[lower] case final key?) return key;
  if (lower.length == 1 && RegExp(r'[a-z0-9]').hasMatch(lower)) {
    return LogicalKeyboardKey.findKeyByKeyId(lower.codeUnitAt(0));
  }
  return null;
}

/// The activator for [text], like `Ctrl+Shift+K`, or null when it names no
/// key this understands.
SingleActivator? parseKeys(String text) {
  final parts = text.split('+').map((part) => part.trim()).toList();
  // "Ctrl++" names the plus key: the split leaves two empty parts at the end.
  if (parts.length >= 2 && parts.last.isEmpty && parts[parts.length - 2].isEmpty) {
    parts
      ..removeLast()
      ..last = '=';
  }
  var control = false, shift = false, alt = false, meta = false;
  for (final modifier in parts.take(parts.length - 1)) {
    switch (modifier.toLowerCase()) {
      case 'ctrl' || 'control':
        control = true;
      case 'shift':
        shift = true;
      case 'alt':
        alt = true;
      case 'meta' || 'super' || 'win':
        meta = true;
      default:
        return null;
    }
  }
  final key = _keyNamed(parts.last);
  if (key == null) return null;
  return SingleActivator(key, control: control, shift: shift, alt: alt, meta: meta);
}

/// How [activator] is shown in menus, like `Ctrl+Shift+P`.
String describeKeys(SingleActivator activator) {
  final key = activator.trigger;
  final name = switch (key) {
    LogicalKeyboardKey.enter => 'Return',
    LogicalKeyboardKey.arrowUp => 'Up',
    LogicalKeyboardKey.arrowDown => 'Down',
    LogicalKeyboardKey.arrowLeft => 'Left',
    LogicalKeyboardKey.arrowRight => 'Right',
    _ => key.keyLabel.length == 1 ? key.keyLabel.toUpperCase() : key.keyLabel,
  };
  return [
    if (activator.control) 'Ctrl',
    if (activator.shift) 'Shift',
    if (activator.alt) 'Alt',
    if (activator.meta) 'Super',
    name,
  ].join('+');
}

/// Whether the key [event] is [activator]'s.
bool pressed(SingleActivator activator, KeyEvent event) =>
    activator.accepts(event, HardwareKeyboard.instance);
