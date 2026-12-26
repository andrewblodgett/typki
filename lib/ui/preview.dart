/// The card as Anki will show it: the front, a rule, the back, on a rounded
/// card, optionally at phone width. A side that stops compiling keeps its
/// last picture, dimmed.
library;

import 'dart:math' as math;

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'widgets.dart';

const cssPixelsPerPoint = 96 / 72;
const phoneWidth = 360.0;
const framePaddingX = 24.0;
const framePaddingY = 28.0;
const dividerMargin = 22.0;
const emptySideHeight = 24.0;
const failedOpacity = 0.35;

final _viewBox = RegExp(r'viewBox="0 0 ([\d.]+) ([\d.]+)"');

/// A Typst SVG's size in points, from its viewBox, or null when it has none.
Size? svgSizeInPoints(String svg) {
  final match = _viewBox.firstMatch(svg);
  if (match == null) return null;
  final size = Size(double.parse(match[1]!), double.parse(match[2]!));
  return size.isEmpty ? null : size;
}

/// What the preview shows for one side.
@immutable
class SideImage {
  const SideImage({this.svg = '', this.failed = false});

  /// The last picture that compiled, or empty.
  final String svg;

  /// Whether the side's current text does not compile.
  final bool failed;

  /// [svg] when the side compiled again, else this picture, dimmed.
  SideImage next(String? svg) =>
      svg == null ? SideImage(svg: this.svg, failed: true) : SideImage(svg: svg);
}

/// One card side drawn at its natural size, shrunk to fit [maxWidth].
class SvgSide extends StatelessWidget {
  const SvgSide({
    super.key,
    required this.svg,
    required this.maxWidth,
    this.scale = cssPixelsPerPoint,
  });

  final String svg;
  final double maxWidth;

  /// Pixels per point at natural size.
  final double scale;

  @override
  Widget build(BuildContext context) {
    final points = svgSizeInPoints(svg);
    if (points == null) return const SizedBox(height: emptySideHeight);
    final natural = points * scale;
    final shrink = math.min(1.0, maxWidth / natural.width);
    return SvgPicture.string(
      svg,
      width: natural.width * shrink,
      height: natural.height * shrink,
      theme: SvgTheme(currentColor: Look.of(context).colors.ink),
    );
  }
}

class CardPreview extends StatelessWidget {
  const CardPreview({
    super.key,
    required this.front,
    required this.back,
    required this.phone,
    required this.onPhoneChanged,
  });

  final SideImage front;
  final SideImage back;
  final bool phone;
  final ValueChanged<bool> onPhoneChanged;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Caption(
          'Preview',
          trailing: [
            Button(
              'Phone width',
              kind: ButtonKind.text,
              color: phone ? null : look.colors.detail,
              canFocus: false,
              onTap: () => onPhoneChanged(!phone),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final available = constraints.maxWidth - 2 * framePaddingX;
              final contentWidth = math.max(
                1.0,
                phone ? math.min(available, phoneWidth) : available,
              );
              return SingleChildScrollView(
                child: Center(
                  child: Container(
                    key: const ValueKey('card-frame'),
                    width: contentWidth + 2 * framePaddingX,
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.symmetric(
                      horizontal: framePaddingX,
                      vertical: framePaddingY,
                    ),
                    decoration: BoxDecoration(
                      color: look.cardBackground,
                      borderRadius: BorderRadius.circular(look.corners.panel),
                    ),
                    child: Column(
                      children: [
                        _side(front, contentWidth, 'front'),
                        Container(
                          height: 1,
                          margin: const EdgeInsets.symmetric(vertical: dividerMargin),
                          color: look.colors.rule,
                        ),
                        _side(back, contentWidth, 'back'),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _side(SideImage side, double width, String name) => Opacity(
    key: ValueKey('preview-$name'),
    opacity: side.failed ? failedOpacity : 1,
    child: side.svg.isEmpty
        ? const SizedBox(height: emptySideHeight)
        : SvgSide(svg: side.svg, maxWidth: width),
  );
}
