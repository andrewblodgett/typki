import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:typki/core/settings.dart';

void main() {
  late Directory home;

  setUp(() => home = Directory.systemTemp.createTempSync('typki-home-'));
  tearDown(() => home.deleteSync(recursive: true));

  Map<String, String> environment() => {'HOME': home.path};

  void writeQtSettings(String text) {
    final file = qtSettingsFile(environment())..parent.createSync(recursive: true);
    file.writeAsStringSync(text);
  }

  test('Qt settings are read from the General section, quotes and escapes removed', () {
    final values = parseQtSettings(
      '[General]\nlibrary_path="/home/a, b/lib"\ntheme=Nord\n\n[Other]\nlibrary_path=/wrong\n',
    );
    expect(values, {'library_path': '/home/a, b/lib', 'theme': 'Nord'});
    expect(
      parseQtSettings(
        r'[General]'
        '\nname="say \\"hi\\""',
      ),
      {'name': 'say "hi"'},
    );
  });

  test('the library asked for wins, with ~ expanded', () {
    writeQtSettings('[General]\nlibrary_path=/stored\n');
    final library = resolveLibrary(requested: '~/cards', environment: environment());
    expect(library.path, '${home.path}/cards');
  });

  test('the library the Qt app remembered is used next', () {
    writeQtSettings('[General]\nlibrary_path=/stored/library\n');
    expect(resolveLibrary(environment: environment()).path, '/stored/library');
  });

  test('with no settings the default library is used', () {
    expect(resolveLibrary(environment: environment()).path, '${home.path}/typki-library');
  });

  test("the app's own settings win over the Qt app's, which seed them", () {
    writeQtSettings('[General]\nlibrary_path=/qt\ntheme=Nord\nanki_connected_once=true\n');
    final seeded = AppSettings.load(
      appSettingsFile(environment()),
      qtSettings: qtSettingsFile(environment()),
    );
    expect((seeded.libraryPath, seeded.theme, seeded.ankiConnectedOnce), ('/qt', 'Nord', true));
    seeded
      ..libraryPath = '/flutter'
      ..save();
    expect(resolveLibrary(environment: environment()).path, '/flutter');
    final reloaded = AppSettings.load(appSettingsFile(environment()));
    expect((reloaded.libraryPath, reloaded.theme), ('/flutter', 'Nord'));
  });

  test('the frost opacity is remembered, and kept within its range', () {
    final file = appSettingsFile(environment());
    expect(AppSettings.load(file).frostOpacity, defaultFrostOpacity);
    AppSettings(file, frostOpacity: 0.6).save();
    expect(AppSettings.load(file).frostOpacity, 0.6);
    final settings = AppSettings(file)..frostOpacity = 0.1;
    expect(settings.frostOpacity, lowestFrostOpacity);
    settings.frostOpacity = 2;
    expect(settings.frostOpacity, highestFrostOpacity);
  });
}
