/// The keyboard shortcuts, and the `[shortcuts]` table in the library's
/// `settings.toml` that changes them:
///
/// ```toml
/// [shortcuts]
/// new_card = "Ctrl+S"
/// ```
///
/// Only that one table matters, so this reads the small part of TOML it needs
/// (tables, `key = "string"` pairs and comments) rather than all of TOML.
library;

import 'dart:io';

const settingsFileName = 'settings.toml';

class ShortcutAction {
  const ShortcutAction(this.key, this.label, this.defaultKeys);

  final String key;
  final String label;

  /// Like `Ctrl+Return` or `Ctrl+Shift+P`.
  final String defaultKeys;
}

const shortcutActions = [
  ShortcutAction('new_card', 'New card', 'Ctrl+Return'),
  ShortcutAction('focus_back', 'Jump to back editor', 'Ctrl+Down'),
  ShortcutAction('focus_front', 'Jump to front editor', 'Ctrl+Up'),
  ShortcutAction('focus_deck', 'Choose deck', 'Ctrl+D'),
  ShortcutAction('focus_template', 'Choose template', 'Ctrl+T'),
  ShortcutAction('focus_tags', 'Edit tags', 'Ctrl+G'),
  ShortcutAction('show_capture', 'Show capture', 'Ctrl+1'),
  ShortcutAction('show_browse', 'Show browser', 'Ctrl+2'),
  ShortcutAction('show_global', 'Show global header', 'Ctrl+3'),
  ShortcutAction('search', 'Search cards', 'Ctrl+F'),
  ShortcutAction('toggle_phone', 'Phone-width preview', 'Ctrl+Shift+P'),
];

/// The shortcuts after the library's overrides, and what was wrong with them.
final class ShortcutSettings {
  const ShortcutSettings(this.keysByAction, this.problems);

  final Map<String, String> keysByAction;
  final List<String> problems;
}

ShortcutSettings loadShortcuts(Directory libraryRoot) {
  final keys = {for (final action in shortcutActions) action.key: action.defaultKeys};
  final file = File('${libraryRoot.path}/$settingsFileName');
  if (!file.existsSync()) return ShortcutSettings(keys, const []);
  final Map<String, Map<String, Object>> tables;
  try {
    tables = parseTomlTables(file.readAsStringSync());
  } on FormatException catch (error) {
    return ShortcutSettings(keys, ['$settingsFileName: ${error.message}']);
  } on FileSystemException catch (error) {
    return ShortcutSettings(keys, ['$settingsFileName: ${error.message}']);
  }
  final problems = <String>[];
  for (final MapEntry(:key, :value) in (tables['shortcuts'] ?? const {}).entries) {
    if (!keys.containsKey(key)) {
      problems.add("$settingsFileName: unknown shortcut '$key'");
    } else if (value is! String) {
      problems.add("$settingsFileName: shortcut '$key' must be a string");
    } else {
      keys[key] = value;
    }
  }
  return ShortcutSettings(keys, problems);
}

final _tableHeader = RegExp(r'^\[\s*([A-Za-z0-9_.-]+)\s*\]$');
final _pair = RegExp(r'^([A-Za-z0-9_-]+)\s*=\s*(.*)$');

/// The tables of a TOML file, each mapping keys to strings or, for any value
/// that is not a string, its raw text. Throws [FormatException] naming the
/// line for anything else.
Map<String, Map<String, Object>> parseTomlTables(String text) {
  final tables = <String, Map<String, Object>>{'': {}};
  var table = tables['']!;
  final lines = text.split('\n');
  for (var index = 0; index < lines.length; index++) {
    final line = _withoutComment(lines[index]).trim();
    if (line.isEmpty) continue;
    if (_tableHeader.firstMatch(line) case final header?) {
      table = tables.putIfAbsent(header[1]!, () => {});
      continue;
    }
    final pair = _pair.firstMatch(line);
    if (pair == null) throw FormatException('line ${index + 1}: expected key = value');
    final raw = pair[2]!.trim();
    table[pair[1]!] = _stringValue(raw) ?? _RawValue(raw);
  }
  return tables;
}

/// A value that is not a string, kept only so it can be reported.
final class _RawValue {
  const _RawValue(this.text);

  final String text;

  @override
  String toString() => text;
}

String? _stringValue(String raw) {
  if (raw.length >= 2 && raw.startsWith("'") && raw.endsWith("'")) {
    return raw.substring(1, raw.length - 1);
  }
  if (raw.length >= 2 && raw.startsWith('"') && raw.endsWith('"')) {
    return raw
        .substring(1, raw.length - 1)
        .replaceAllMapped(RegExp(r'\\(.)'), (match) => match[1] == 'n' ? '\n' : match[1]!);
  }
  return null;
}

/// [line] without a `#` comment, leaving a `#` inside quotes alone.
String _withoutComment(String line) {
  String? quote;
  for (var index = 0; index < line.length; index++) {
    final character = line[index];
    if (quote != null) {
      if (character == '\\' && quote == '"') {
        index++;
      } else if (character == quote) {
        quote = null;
      }
    } else if (character == '"' || character == "'") {
      quote = character;
    } else if (character == '#') {
      return line.substring(0, index);
    }
  }
  return line;
}
