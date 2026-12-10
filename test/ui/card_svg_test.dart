import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

/// A real card as Typki stores it: glyphs drawn through `<symbol>` and `<use>`,
/// ink as currentColor, and an #rrggbbaa color.
const cardFixture = 'test/fixtures/mean_value_theorem.svg';

void main() {
  testWidgets('flutter_svg draws a stored card in the theme ink', (tester) async {
    const ink = Color(0xFFD3C6AA);
    final key = GlobalKey();
    await tester.pumpWidget(
      Center(
        child: RepaintBoundary(
          key: key,
          child: SvgPicture.string(
            File(cardFixture).readAsStringSync(),
            width: 400,
            theme: const SvgTheme(currentColor: ink),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);

    final pixels = await tester.runAsync(() async {
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    });
    var inked = 0;
    for (var offset = 0; offset < pixels!.lengthInBytes; offset += 4) {
      final opaque = pixels.getUint8(offset + 3) == 255;
      if (opaque &&
          Color.fromARGB(
                255,
                pixels.getUint8(offset),
                pixels.getUint8(offset + 1),
                pixels.getUint8(offset + 2),
              ) ==
              ink) {
        inked++;
      }
    }
    expect(inked, greaterThan(100), reason: 'the glyphs are drawn in the ink color');
  });
}
