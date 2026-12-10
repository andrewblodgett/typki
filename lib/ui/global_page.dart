/// The Global page: the header every card is compiled with, and a sample
/// card rendered with it as you type.
library;

import 'package:flutter/widgets.dart';

import 'capture_page.dart';
import 'editor/editor_field.dart';
import 'editor/typst_editor.dart';
import 'global_session.dart';
import 'preview.dart';
import 'widgets.dart';

class GlobalPage extends StatelessWidget {
  const GlobalPage({super.key, required this.session, required this.reservedKeys});

  final GlobalSession session;
  final Set<SingleActivator> reservedKeys;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) => Padding(
      padding: pagePadding,
      child: SplitPanes(
        left: EditorField(
          caption: 'Header',
          message: session.message,
          onJump: (diagnostic) {
            session.header.jumpTo(diagnostic.line!, diagnostic.column ?? 1);
            session.headerFocus.requestFocus();
          },
          editor: TypstEditor(
            controller: session.header,
            focusNode: session.headerFocus,
            catalog: session.catalog,
            reservedKeys: reservedKeys,
          ),
        ),
        right: CardPreview(
          front: session.frontImage,
          back: session.backImage,
          phone: session.phone,
          onPhoneChanged: session.setPhone,
        ),
      ),
    ),
  );
}
