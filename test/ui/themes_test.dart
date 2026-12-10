import 'package:flutter_test/flutter_test.dart';
import 'package:typki/ui/themes.dart';

void main() {
  test('every theme has its own name', () {
    final names = [for (final theme in themes) theme.name];
    expect(names.toSet(), hasLength(names.length));
  });

  test('dark themes come before light ones in the menu', () {
    final firstLight = themes.indexWhere((theme) => !theme.dark);
    expect(themes.skip(firstLight).every((theme) => !theme.dark), isTrue);
  });

  test('an unknown or missing theme name falls back to the default', () {
    expect(findTheme('no such theme'), defaultTheme);
    expect(findTheme(null), defaultTheme);
    expect(findTheme(themes.last.name), themes.last);
  });

  test('the default theme is the frosted one', () {
    expect(defaultTheme.frosted, isTrue);
  });
}
