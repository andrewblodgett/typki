/// Minimize, maximize and close, at the right of the top bar, since the window
/// has no title bar of its own. Drawn the same way as minimalist_journal's.
library;

import 'package:flutter/widgets.dart';

import '../platform/window.dart';
import 'look.dart';
import 'widgets.dart';

const windowButtonWidth = 44.0;
const windowButtonHeight = 36.0;

/// The red a close button turns under the pointer, on every theme.
const closeHoverColor = Color(0xffc42b1c);

class WindowButtons extends StatelessWidget {
  const WindowButtons({super.key, required this.window, required this.onClose});

  final AppWindow window;

  /// Saves, then closes the window.
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: window,
    builder: (context, _) {
      final maximized = window.state.maximized;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _WindowButton(glyph: _Glyph.minimize, tip: 'Minimize', onTap: window.minimize),
          _WindowButton(
            glyph: maximized ? _Glyph.restore : _Glyph.maximize,
            tip: maximized ? 'Restore' : 'Maximize',
            onTap: window.toggleMaximize,
          ),
          _WindowButton(glyph: _Glyph.close, tip: 'Close', onTap: onClose),
        ],
      );
    },
  );
}

enum _Glyph { minimize, maximize, restore, close }

class _WindowButton extends StatelessWidget {
  const _WindowButton({required this.glyph, required this.tip, required this.onTap});

  final _Glyph glyph;
  final String tip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Look.of(context).theme;
    final closing = glyph == _Glyph.close;
    return HoverTip(
      message: tip,
      child: Clickable(
        key: ValueKey('window-${glyph.name}'),
        canFocus: false,
        onTap: onTap,
        builder: (context, hovered, _) => Container(
          width: windowButtonWidth,
          height: windowButtonHeight,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: hovered ? (closing ? closeHoverColor : theme.raised) : null,
            borderRadius: BorderRadius.circular(6),
          ),
          child: CustomPaint(
            size: const Size(10, 10),
            painter: _GlyphPainter(
              glyph,
              hovered && closing ? const Color(0xffffffff) : (hovered ? theme.text : theme.muted),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.glyph, this.color);

  final _Glyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    final (w, h) = (size.width, size.height);
    switch (glyph) {
      case _Glyph.minimize:
        canvas.drawLine(Offset(0, h / 2 + 0.5), Offset(w, h / 2 + 0.5), pen);
      case _Glyph.maximize:
        canvas.drawRect(Rect.fromLTWH(0.5, 0.5, w - 1, h - 1), pen);
      case _Glyph.restore:
        canvas.drawRect(Rect.fromLTWH(0.5, 2.5, w - 3, h - 3), pen);
        canvas.drawPath(
          Path()
            ..moveTo(2.5, 2.5)
            ..lineTo(2.5, 0.5)
            ..lineTo(w - 0.5, 0.5)
            ..lineTo(w - 0.5, h - 2.5)
            ..lineTo(w - 2.5, h - 2.5),
          pen,
        );
      case _Glyph.close:
        canvas.drawLine(Offset.zero, Offset(w, h), pen);
        canvas.drawLine(Offset(w, 0), Offset(0, h), pen);
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) => old.glyph != glyph || old.color != color;
}
