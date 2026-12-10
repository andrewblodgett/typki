/// The current theme and type, handed down the widget tree, so a widget asks
/// `Look.of(context)` instead of being passed them.
library;

import 'package:flutter/widgets.dart';

import 'themes.dart';

const uiFontFamilies = ['Inter', 'Inter Variable', 'Cantarell', 'Noto Sans'];
const codeFontFamilies = [
  'JetBrains Mono',
  'Cascadia Code',
  'Fira Code',
  'Iosevka',
  'Source Code Pro',
  'Fira Mono',
  'Ubuntu Mono',
  'DejaVu Sans Mono',
];
const uiFontSize = 14.0;
const codeFontSize = 15.0;

/// How round panels, fields and cards are.
const panelRadius = 10.0;

/// Editors, fields and cards on frosted glass: a faint white over the window's
/// glass, so they sit a little lighter than it without tinting the desktop.
/// Over Cosmic Glass's ground it gives about the theme's opaque panel color.
const frostedPane = Color(0x1cffffff);

@immutable
class Look {
  Look(this.theme, {this.frostOpacity})
    : ui = TextStyle(
        fontFamily: uiFontFamilies.first,
        fontFamilyFallback: uiFontFamilies.sublist(1),
        fontSize: uiFontSize,
        height: 1.3,
        color: theme.text,
      ),
      code = TextStyle(
        fontFamily: codeFontFamilies.first,
        fontFamilyFallback: codeFontFamilies.sublist(1),
        fontSize: codeFontSize,
        height: 1.4,
        color: theme.text,
      );

  final TypkiTheme theme;

  /// How opaque the window is while it is frosted glass, or null while it is
  /// not: the theme is not frosted, or the desktop cannot blur.
  final double? frostOpacity;

  bool get frosted => frostOpacity != null;

  /// The window's background.
  Color get ground => switch (frostOpacity) {
    final opacity? => theme.chrome.withValues(alpha: opacity),
    null => theme.chrome,
  };

  /// Editors, fields and cards.
  Color get surface => frosted ? frostedPane : theme.panel;

  /// Interface text.
  final TextStyle ui;

  /// Typst source.
  final TextStyle code;

  TextStyle get muted => ui.copyWith(color: theme.muted);
  TextStyle get caption => muted.copyWith(fontWeight: FontWeight.w600);

  static Look of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LookScope>()!.look;
}

class LookScope extends InheritedWidget {
  const LookScope({super.key, required this.look, required super.child});

  final Look look;

  @override
  bool updateShouldNotify(LookScope oldWidget) =>
      look.theme != oldWidget.look.theme || look.frostOpacity != oldWidget.look.frostOpacity;
}
