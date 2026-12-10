import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:typki/core/library/shortcut_settings.dart';

void main() {
  late Directory library;

  setUp(() => library = Directory.systemTemp.createTempSync('typki-shortcuts-'));
  tearDown(() => library.deleteSync(recursive: true));

  ShortcutSettings withSettings(String text) {
    File('${library.path}/$settingsFileName').writeAsStringSync(text);
    return loadShortcuts(library);
  }

  test('without a settings file every shortcut has its default', () {
    final settings = loadShortcuts(library);
    expect(settings.keysByAction['new_card'], 'Ctrl+Return');
    expect(settings.problems, isEmpty);
  });

  test('overrides apply, and mistakes are reported without stopping the rest', () {
    final settings = withSettings('''
# my keys
[other]
x = 1

[shortcuts]
new_card = "Ctrl+S"   # saves
search = 'Ctrl+K'
bogus = "Ctrl+B"
focus_tags = 3
''');
    expect(settings.keysByAction['new_card'], 'Ctrl+S');
    expect(settings.keysByAction['search'], 'Ctrl+K');
    expect(settings.keysByAction['focus_tags'], 'Ctrl+G');
    expect(settings.problems, [
      "settings.toml: unknown shortcut 'bogus'",
      "settings.toml: shortcut 'focus_tags' must be a string",
    ]);
  });

  test('a hash inside quotes is not a comment', () {
    expect(withSettings('[shortcuts]\nsearch = "Ctrl+#"\n').keysByAction['search'], 'Ctrl+#');
  });

  test('a file that cannot be read keeps the defaults and says which line', () {
    final settings = withSettings('[shortcuts]\nnew_card "Ctrl+S"\n');
    expect(settings.keysByAction['new_card'], 'Ctrl+Return');
    expect(settings.problems.single, 'settings.toml: line 2: expected key = value');
  });
}
