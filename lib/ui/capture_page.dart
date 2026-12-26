/// The Capture page: deck, template and tags, the front and back editors,
/// and the card's preview.
library;

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/widgets.dart';

import 'capture_session.dart';
import 'editor/editor_field.dart';
import 'editor/typst_controller.dart';
import 'editor/typst_editor.dart';
import 'preview.dart';
import 'widgets.dart';

const pagePadding = EdgeInsets.fromLTRB(16, 12, 16, 4);
const deckWidth = 220.0;
const templateWidth = 170.0;
const saveStatusWidth = 260.0;

class CapturePage extends StatelessWidget {
  const CapturePage({
    super.key,
    required this.session,
    required this.reservedKeys,
    required this.newCardKeys,
  });

  final CaptureSession session;

  /// The app's shortcuts, which the editors leave alone.
  final Set<SingleActivator> reservedKeys;

  /// The shortcut for "Save & new", shown on the button's hover tip.
  final String newCardKeys;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) => Padding(
      padding: pagePadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Toolbar(session: session, newCardKeys: newCardKeys),
          const SizedBox(height: 8),
          Expanded(
            child: SplitPanes(
              left: Column(
                children: [
                  Expanded(
                    child: _field(session.front, session.frontFocus, 'Front', session.frontMessage),
                  ),
                  Expanded(
                    child: _field(session.back, session.backFocus, 'Back', session.backMessage),
                  ),
                ],
              ),
              right: CardPreview(
                front: session.frontImage,
                back: session.backImage,
                phone: session.phone,
                onPhoneChanged: session.setPhone,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _field(
    TypstController controller,
    FocusNode focus,
    String caption,
    FieldMessage message,
  ) => EditorField(
    caption: caption,
    message: message,
    onJump: (diagnostic) {
      controller.jumpTo(diagnostic.line!, diagnostic.column ?? 1);
      focus.requestFocus();
    },
    editor: TypstEditor(
      controller: controller,
      focusNode: focus,
      catalog: session.catalog,
      header: () => session.headerText,
      reservedKeys: reservedKeys,
    ),
  );
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({required this.session, required this.newCardKeys});

  final CaptureSession session;
  final String newCardKeys;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final status = session.saveStatus;
    return Row(
      children: [
        SizedBox(
          width: deckWidth,
          child: SuggestionField(
            controller: session.deck,
            focusNode: session.deckFocus,
            hint: 'Deck',
            suggestions: session.deckSuggestions,
            onChosen: session.chooseDeck,
            showOnFocus: true,
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: templateWidth,
          child: TemplateButton(session: session),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SuggestionField(
            controller: session.tags,
            focusNode: session.tagsFocus,
            hint: 'Tags',
            suggestions: session.tagSuggestions,
            onChosen: session.insertTag,
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: saveStatusWidth),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: HoverTip(
              message: status,
              child: Text(
                status,
                key: const ValueKey('save-status'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: look.type.text.copyWith(
                  color: session.saveStatusIsError ? look.colors.error : look.colors.detail,
                ),
              ),
            ),
          ),
        ),
        if (session.reviewing) ...[
          Button('Discard', kind: ButtonKind.text, canFocus: false, onTap: session.discardReview),
          const SizedBox(width: 8),
          Button('Save', kind: ButtonKind.primary, canFocus: false, onTap: session.approveReview),
        ] else
          HoverTip(
            message: newCardKeys,
            child: Button(
              'Save & new',
              kind: ButtonKind.primary,
              canFocus: false,
              onTap: session.newCard,
            ),
          ),
      ],
    );
  }
}

/// The template the card is written with; choosing another starts a new
/// card from it.
class TemplateButton extends StatelessWidget {
  const TemplateButton({super.key, required this.session});

  final CaptureSession session;

  /// Opens the list of templates under [context]'s button.
  static void open(BuildContext context, CaptureSession session) {
    final templates = session.templates;
    final current = templates.indexWhere((template) => template.name == session.templateName);
    showMenuAt(context, belowWidget(context), [
      [
        for (final template in templates)
          MenuItem(
            template.title,
            () => session.chooseTemplate(template.name),
            checked: template.name == session.templateName,
          ),
      ],
    ], highlighted: current < 0 ? 0 : current);
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Clickable(
      onTap: () => open(context, session),
      builder: (context, hovered, focused) => Container(
        constraints: BoxConstraints(minHeight: look.controlHeight),
        padding: const EdgeInsets.only(left: 12, right: 8),
        decoration: BoxDecoration(
          color: hovered ? look.colors.buttonHover : look.colors.button,
          borderRadius: BorderRadius.circular(look.corners.button),
          border: Border.all(color: focused ? look.colors.accentText : clear),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                session.template.title,
                overflow: TextOverflow.ellipsis,
                style: look.type.text,
              ),
            ),
            CosmicIconView(CosmicIcon.opensDown, color: look.colors.ink),
          ],
        ),
      ),
    );
  }
}
