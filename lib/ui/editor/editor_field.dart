/// An editor with its caption above and, below, the first compile error or
/// warning in it (click to jump there; hover for all of them, with hints).
library;

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/widgets.dart';

import '../../core/render/diagnostics.dart';
import '../widgets.dart';

const messageHeight = 24.0;

/// How a diagnostic reads under its editor.
String fieldText(Diagnostic diagnostic) {
  if (diagnostic.inCard) return 'Line ${diagnostic.line}: ${diagnostic.message}';
  if (diagnostic.file != null && diagnostic.line != null) {
    return '${diagnostic.file} line ${diagnostic.line}: ${diagnostic.message}';
  }
  return diagnostic.message;
}

/// What an editor field shows under its editor.
@immutable
class FieldMessage {
  const FieldMessage({this.text = '', this.severity, this.details = '', this.jumpTo});

  /// Errors first, then warnings; the first one is shown, with a count of
  /// the rest.
  factory FieldMessage.fromDiagnostics(List<Diagnostic> diagnostics) {
    if (diagnostics.isEmpty) return const FieldMessage();
    final ordered = [
      ...diagnostics.where((diagnostic) => diagnostic.severity == Severity.error),
      ...diagnostics.where((diagnostic) => diagnostic.severity != Severity.error),
    ];
    final first = ordered.first;
    final more = ordered.length > 1 ? '   +${ordered.length - 1} more' : '';
    final details = [
      for (final diagnostic in ordered)
        [fieldText(diagnostic), for (final hint in diagnostic.hints) '  hint: $hint'].join('\n'),
    ].join('\n');
    return FieldMessage(
      text: fieldText(first) + more,
      severity: first.severity,
      details: details,
      jumpTo: first.inCard ? first : null,
    );
  }

  /// A problem with the card as a whole, like "The back is empty".
  const FieldMessage.problem(this.text) : severity = Severity.error, details = '', jumpTo = null;

  final String text;
  final Severity? severity;
  final String details;

  /// The diagnostic a click on the message jumps to.
  final Diagnostic? jumpTo;
}

class EditorField extends StatelessWidget {
  const EditorField({
    super.key,
    required this.caption,
    required this.editor,
    required this.message,
    this.onJump,
    this.trailing = const [],
  });

  final String caption;
  final Widget editor;
  final FieldMessage message;
  final void Function(Diagnostic diagnostic)? onJump;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final color = switch (message.severity) {
      Severity.error => look.colors.error,
      Severity.warning => look.colors.warning,
      null => look.colors.detail,
    };
    final target = message.jumpTo;
    final line = Text(
      message.text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: look.type.text.copyWith(color: color),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Caption(caption, trailing: trailing),
        const SizedBox(height: 4),
        Expanded(child: editor),
        SizedBox(
          height: messageHeight,
          child: Padding(
            padding: const EdgeInsets.only(left: 2, top: 4),
            child: HoverTip(
              message: message.details.isEmpty ? message.text : message.details,
              child: target == null || onJump == null
                  ? line
                  : GestureDetector(onTap: () => onJump!(target), child: line),
            ),
          ),
        ),
      ],
    );
  }
}
