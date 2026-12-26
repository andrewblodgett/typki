/// Where Typki keeps things: the app's settings, the library, and the state
/// folder holding the outbox and the cards waiting for review.
///
/// The app keeps its settings in `~/.config/typki/settings.json`. The first
/// time it runs, it starts them from what the Qt app saved in `typki.conf`, so
/// the library, theme and first-run state carry over.
library;

import 'dart:convert';
import 'dart:io';

import 'library/files.dart';

const libraryPathSetting = 'library_path';
const ankiConnectedOnceSetting = 'anki_connected_once';
const lookSetting = 'look';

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

/// The app's own settings file, `~/.config/typki/settings.json`.
File appSettingsFile([Map<String, String>? environment]) =>
    File('${qtSettingsFile(environment).parent.path}/settings.json');

/// What the app remembers between runs.
class AppSettings {
  AppSettings(this.file, {this.libraryPath, this.look, this.ankiConnectedOnce = false});

  /// The settings in [file], else what the Qt app saved, else none.
  factory AppSettings.load(File file, {File? qtSettings}) {
    if (file.existsSync()) {
      try {
        final data = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
        return AppSettings(
          file,
          libraryPath: data[libraryPathSetting] as String?,
          look: data[lookSetting] as Map<String, Object?>? ?? _olderLook(data['theme']),
          ankiConnectedOnce: data[ankiConnectedOnceSetting] == true,
        );
      } on FormatException {
        // A damaged file is replaced the next time settings are saved.
      } on TypeError {
        // Likewise for one with the wrong shape.
      }
    }
    if (qtSettings != null && qtSettings.existsSync()) {
      final qt = parseQtSettings(qtSettings.readAsStringSync());
      return AppSettings(
        file,
        libraryPath: qt[libraryPathSetting],
        look: _olderLook(qt['theme']),
        ankiConnectedOnce: qt[ankiConnectedOnceSetting] == 'true',
      );
    }
    return AppSettings(file);
  }

  final File file;
  String? libraryPath;

  /// How the app looks, as cosmic_kit's LookSettings writes it; null until it
  /// is changed. Kept as it is here, because the command line, which has no
  /// Flutter to read it with, loads these settings too.
  Map<String, Object?>? look;

  /// Whether Anki has ever answered; until it has, the app opens on setup.
  bool ankiConnectedOnce;

  void save() => writeTextAtomically(
    file,
    const JsonEncoder.withIndent('  ').convert({
      libraryPathSetting: libraryPath,
      lookSetting: look,
      ankiConnectedOnceSetting: ankiConnectedOnce,
    }),
  );
}

/// The look from when Typki had its own themes, where cosmic_kit has the same
/// one: the theme to wear if you turn from the desktop's look to one theme.
Map<String, Object?>? _olderLook(Object? theme) => switch (theme) {
  'Gruvbox' => const {'theme': 'gruvbox'},
  'Solarized Dark' => const {'theme': 'solarized-dark'},
  'Solarized Light' => const {'theme': 'solarized-light'},
  _ => null,
};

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

/// The library to use: the one asked for, else the one the app remembers
/// (in its own settings, or the Qt app's), else the default.
Directory resolveLibrary({String? requested, Map<String, String>? environment}) {
  if (requested != null) return Directory(expandHome(requested, environment)).absolute;
  final settings = AppSettings.load(
    appSettingsFile(environment),
    qtSettings: qtSettingsFile(environment),
  );
  final stored = settings.libraryPath;
  if (stored != null && stored.isNotEmpty) return Directory(stored);
  return defaultLibrary(environment);
}

String expandHome(String path, [Map<String, String>? environment]) {
  if (path == '~') return homeDirectory(environment);
  if (path.startsWith('~/')) return '${homeDirectory(environment)}${path.substring(1)}';
  return path;
}
