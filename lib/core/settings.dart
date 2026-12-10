/// Where Typki keeps things: the library, and the state folder holding the
/// outbox and the cards waiting for review. Until the Flutter app has its own
/// settings file (stage 4), the library path is read from the Qt app's
/// settings, so the command line and both apps agree on one library.
library;

import 'dart:io';

const libraryPathSetting = 'library_path';

/// Cards saved while Anki was closed. The app sends them once it connects.
const outboxDirectoryName = 'outbox';

/// Cards an agent drafted, waiting for you to review them in the app.
const reviewDirectoryName = 'review';

String homeDirectory([Map<String, String>? environment]) =>
    (environment ?? Platform.environment)['HOME'] ?? '/';

/// The default library, `~/typki-library`.
Directory defaultLibrary([Map<String, String>? environment]) =>
    Directory('${homeDirectory(environment)}/typki-library');

/// Where Qt kept Typki's state, `~/.local/share/typki/typki`. The Flutter app
/// keeps the same folder, so queued cards survive the switch.
Directory stateDirectory([Map<String, String>? environment]) {
  final env = environment ?? Platform.environment;
  final dataHome = env['XDG_DATA_HOME'] ?? '${homeDirectory(env)}/.local/share';
  return Directory('$dataHome/typki/typki');
}

/// The file Qt kept Typki's settings in, `~/.config/typki/typki.conf`.
File qtSettingsFile([Map<String, String>? environment]) {
  final env = environment ?? Platform.environment;
  final configHome = env['XDG_CONFIG_HOME'] ?? '${homeDirectory(env)}/.config';
  return File('$configHome/typki/typki.conf');
}

/// Reads the `[General]` keys of a Qt INI settings file. Only plain string
/// values are understood, which is all Typki ever stored there; Qt wraps a
/// string in quotes when it holds a comma and escapes quotes and backslashes.
Map<String, String> parseQtSettings(String text) {
  final values = <String, String>{};
  var section = '';
  for (final rawLine in text.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith(';') || line.startsWith('#')) continue;
    if (line.startsWith('[') && line.endsWith(']')) {
      section = line.substring(1, line.length - 1);
      continue;
    }
    final equals = line.indexOf('=');
    if (section != 'General' || equals < 0) continue;
    values[line.substring(0, equals).trim()] = _unquote(line.substring(equals + 1).trim());
  }
  return values;
}

String _unquote(String value) {
  if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
    value = value.substring(1, value.length - 1);
  }
  return value.replaceAllMapped(RegExp(r'\\(.)'), (match) => match[1]!);
}

/// The library to use: the one asked for, else the one the Qt app remembered,
/// else the default.
Directory resolveLibrary({String? requested, Map<String, String>? environment}) {
  if (requested != null) return Directory(_expandHome(requested, environment)).absolute;
  final settings = qtSettingsFile(environment);
  if (settings.existsSync()) {
    final stored = parseQtSettings(settings.readAsStringSync())[libraryPathSetting];
    if (stored != null && stored.isNotEmpty) return Directory(stored);
  }
  return defaultLibrary(environment);
}

String _expandHome(String path, Map<String, String>? environment) {
  if (path == '~') return homeDirectory(environment);
  if (path.startsWith('~/')) return '${homeDirectory(environment)}${path.substring(1)}';
  return path;
}
