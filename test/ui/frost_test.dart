import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:typki/core/settings.dart';
import 'package:typki/ui/frost_strength.dart';
import 'package:typki/ui/look.dart';
import 'package:typki/ui/themes.dart';
import 'package:typki/ui/widgets.dart';

void main() {
  final glass = findTheme('Cosmic Glass');

  test('Cosmic Glass is the one frosted theme', () {
    expect(glass.name, 'Cosmic Glass');
    expect(
      [
        for (final theme in themes)
          if (theme.frosted) theme.name,
      ],
      ['Cosmic Glass'],
    );
  });

  test('a frosted look lets the desktop through the window and the panes', () {
    final look = Look(glass, frostOpacity: 0.78);
    expect(look.ground.a, closeTo(0.78, 0.01));
    expect(look.surface.a, closeTo(paneOpacity, 0.01));
  });

  test('without frost every theme is opaque, Cosmic Glass included', () {
    for (final theme in themes) {
      final look = Look(theme);
      expect((look.ground.a, look.surface.a), (1.0, 1.0), reason: theme.name);
    }
  });

  test('the slider shows how much shows through: 5% to 50%, 22% by default', () {
    expect(FrostStrength.percentFor(highestFrostOpacity), 5);
    expect(FrostStrength.percentFor(lowestFrostOpacity), 50);
    expect(FrostStrength.percentFor(defaultFrostOpacity), 22);
    expect(FrostStrength.opacityFor(22), closeTo(defaultFrostOpacity, 1e-9));
  });

  group('ValueSlider', () {
    Future<List<double>> pumpSlider(WidgetTester tester, {double value = 20}) async {
      final changes = <double>[];
      await tester.pumpWidget(
        LookScope(
          look: Look(glass),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: SizedBox(
                width: 214, // a track of 200 between the thumb's two radii
                child: ValueSlider(
                  value: value,
                  min: 0,
                  max: 100,
                  step: 1,
                  autofocus: true,
                  onChanged: changes.add,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return changes;
    }

    testWidgets('the arrow keys move it a step', (tester) async {
      final changes = await pumpSlider(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      expect(changes, [21, 19]);
    });

    testWidgets('clicking the track jumps there', (tester) async {
      final changes = await pumpSlider(tester);
      final box = tester.getRect(find.byType(ValueSlider));
      await tester.tapAt(Offset(box.left + ValueSlider.thumbRadius + 150, box.center.dy));
      expect(changes, [75]);
    });

    testWidgets('it stays within its range', (tester) async {
      final changes = await pumpSlider(tester, value: 100);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      expect(changes, isEmpty);
    });
  });
}
