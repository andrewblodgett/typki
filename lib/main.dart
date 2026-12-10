/// The Typki app. The Flutter port is being built in stages
/// (docs/flutter-port.md); until it is finished, this window is a placeholder
/// and the Python app is the one to use.
library;

import 'package:flutter/widgets.dart';

void main() => runApp(const TypkiApp());

class TypkiApp extends StatelessWidget {
  const TypkiApp({super.key});

  @override
  Widget build(BuildContext context) => const ColoredBox(
    color: Color(0xFF2D353B),
    child: Center(
      child: Text(
        'Typki is moving to Flutter. Until it is done, use the Python app.',
        textDirection: TextDirection.ltr,
        style: TextStyle(color: Color(0xFFD3C6AA), fontSize: 16),
      ),
    ),
  );
}
