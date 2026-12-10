import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:typki/core/version.dart';

void main() {
  test('typkiVersion matches pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(
      RegExp(r'^version: (\S+)$', multiLine: true).firstMatch(pubspec)?.group(1),
      typkiVersion,
    );
  });
}
