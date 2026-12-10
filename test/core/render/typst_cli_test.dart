import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:typki/core/render/typst_cli.dart';

/// The pinned binary from tool/fetch_typst.sh. Absolute, because a compile runs
/// in the library folder.
final fetchedTypst = File('.typst/typst').absolute.path;

void main() {
  late Directory library;

  setUp(() => library = Directory.systemTemp.createTempSync('typki-test-'));
  tearDown(() => library.deleteSync(recursive: true));

  test('tool/typst_version matches the pinned version', () {
    expect(File('tool/typst_version').readAsStringSync().trim(), pinnedTypstVersion);
  });

  test('the fetched typst is the pinned version', () async {
    expect(await TypstCli(fetchedTypst).version(), pinnedTypstVersion);
  });

  test('a missing binary has no version', () async {
    expect(await TypstCli('${library.path}/no-typst-here').version(), isNull);
  });

  test('compiles the first page to SVG', () async {
    final output = await TypstCli(fetchedTypst).compileSvg(
      r'#set page(width: auto, height: auto)'
      '\n'
      r'$x^2$ #pagebreak() second',
      root: library.path,
    );
    expect(output.ok, isTrue);
    expect(output.svg, startsWith('<svg'));
    expect(output.messages, isEmpty);
  });

  test('reports errors with their location and hints', () async {
    final output = await TypstCli(fetchedTypst).compileSvg('fine\n\$ x^ \$\n', root: library.path);
    expect(output.ok, isFalse);
    expect(output.messages, startsWith('error: expected expression\n'));
    expect(output.messages, contains('┌─ <stdin>:2:4'));
  });

  group('locateTypst', () {
    test('prefers the binary the environment names', () {
      expect(locateTypst(environment: {typstPathVariable: '/opt/typst'}), '/opt/typst');
    });

    test('finds the binary installed beside Typki', () {
      File('${library.path}/typst').writeAsStringSync('');
      final found = locateTypst(
        environment: {},
        runningExecutable: '${library.path}/typki',
        workingDirectory: '/nonexistent',
      );
      expect(found, '${library.path}/typst');
    });

    test('falls back to typst on PATH', () {
      final found = locateTypst(
        environment: {},
        runningExecutable: '${library.path}/typki',
        workingDirectory: library.path,
      );
      expect(found, 'typst');
    });
  });
}
