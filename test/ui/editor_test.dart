import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:typki/core/render/diagnostics.dart';
import 'package:typki/core/typst_syntax/catalog.dart';
import 'package:typki/ui/code_colors.dart';
import 'package:typki/ui/editor/typst_controller.dart';
import 'package:typki/ui/editor/typst_editor.dart';

final _look = Look(const LookSettings(source: LookSource.oneTheme));

const catalog = Catalog({
  'math': {'frac': Entry('frac', 'function')},
  'sym': {'alpha': Entry('alpha', 'symbol', glyph: 'α')},
});

/// An editor alone in a window, focused, with [text] and the caret at its end.
Future<(TypstController, GlobalKey<TypstEditorState>)> pumpEditor(
  WidgetTester tester, {
  String text = '',
  String header = '',
}) async {
  final controller = TypstController()..text = text;
  controller.select(text.length);
  final focus = FocusNode();
  final key = GlobalKey<TypstEditorState>();
  await tester.pumpWidget(
    WidgetsApp(
      color: const Color(0xff000000),
      builder: (context, _) => LookScope(
        look: _look,
        child: Overlay(
          initialEntries: [
            OverlayEntry(
              builder: (context) => TypstEditor(
                key: key,
                controller: controller,
                focusNode: focus,
                catalog: () => catalog,
                header: () => header,
              ),
            ),
          ],
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  return (controller, key);
}

/// Types [text] one character at a time, as the keyboard would.
Future<void> type(WidgetTester tester, String text) async {
  for (final character in text.split('')) {
    final handled = await simulateCharacter(tester, character);
    if (!handled) {
      final state = tester.state<EditableTextState>(find.byType(EditableText));
      final value = state.textEditingValue;
      final selection = value.selection;
      state.userUpdateTextEditingValue(
        TextEditingValue(
          text: value.text.replaceRange(selection.start, selection.end, character),
          selection: TextSelection.collapsed(offset: selection.start + 1),
        ),
        SelectionChangedCause.keyboard,
      );
    }
    await tester.pump();
  }
}

/// Sends the key for [character] and reports whether the editor took it.
Future<bool> simulateCharacter(WidgetTester tester, String character) async {
  // The shifted digit key, as on a US keyboard; the editor reads the character.
  final key = switch (character) {
    '(' => LogicalKeyboardKey.digit9,
    r'$' => LogicalKeyboardKey.digit4,
    '#' => LogicalKeyboardKey.digit3,
    _ => null,
  };
  if (key == null) return false;
  final before = tester.state<EditableTextState>(find.byType(EditableText)).textEditingValue;
  await tester.sendKeyDownEvent(key, character: character);
  await tester.sendKeyUpEvent(key);
  final after = tester.state<EditableTextState>(find.byType(EditableText)).textEditingValue;
  return before != after;
}

void main() {
  testWidgets('typing math offers functions, and Tab takes the first', (tester) async {
    final (controller, editor) = await pumpEditor(tester);
    await type(tester, r'$fr');
    expect(editor.currentState!.completionLabels, contains('frac'));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(controller.text, startsWith(r'$frac('));
    expect(editor.currentState!.completionVisible, isFalse);
  });

  testWidgets('a hash offers the header definitions', (tester) async {
    final (_, editor) = await pumpEditor(tester, header: '#let RRR = \$bb(R)\$\n');
    await type(tester, '#RR');
    expect(editor.currentState!.completionLabels, contains('RRR'));
  });

  testWidgets('Escape closes completion without inserting', (tester) async {
    final (controller, editor) = await pumpEditor(tester);
    await type(tester, r'$fr');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(editor.currentState!.completionVisible, isFalse);
    expect(controller.text, r'$fr$');
  });

  testWidgets('brackets and dollars close themselves', (tester) async {
    final (controller, _) = await pumpEditor(tester);
    await type(tester, r'$');
    expect(controller.text, r'$$');
    expect(controller.value.selection.extentOffset, 1);
  });

  testWidgets('line shortcuts edit whole lines', (tester) async {
    final (controller, _) = await pumpEditor(tester, text: 'one\ntwo');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(controller.text, 'two\none');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.slash);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(controller.text, '// two\none');
  });

  testWidgets('Tab moves between placeholders', (tester) async {
    final (controller, _) = await pumpEditor(tester);
    controller.setSource('#Theorem[«name»][«statement»]');
    await tester.pump();
    expect(controller.value.selection.textInside(controller.text), '«name»');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    expect(controller.value.selection.textInside(controller.text), '«statement»');
  });

  test('the matching bracket is found from either side', () {
    expect(matchingBracketPair('f(a[b])', 2), (1, 6));
    expect(matchingBracketPair('f(a[b])', 7), (6, 1));
    expect(matchingBracketPair('(', 1), isNull);
  });

  testWidgets('colors follow the text as it is edited', (tester) async {
    final (controller, _) = await pumpEditor(tester, text: 'a\nb');
    TextSpan spanFor(String text) {
      final root = controller.buildTextSpan(
        context: tester.element(find.byType(EditableText)),
        withComposing: false,
      );
      return root.children!.cast<TextSpan>().firstWhere((span) => span.text!.contains(text));
    }

    expect(spanFor('b').style?.color, isNot(_look.colors.detail));
    controller.text = '/* a\nb */';
    expect(spanFor('b').style?.color, _look.colors.detail);
  });

  testWidgets('code keeps its colors before, in and after bold text', (tester) async {
    final (controller, _) = await pumpEditor(tester, text: r'$1$ *bold $2$* $3$');
    final root = controller.buildTextSpan(
      context: tester.element(find.byType(EditableText)),
      withComposing: false,
    );
    final spans = root.children!.cast<TextSpan>();
    final numbers = spans
        .where((span) => RegExp(r'^\d$').hasMatch(span.text!))
        .map((span) => span.style!);
    expect(numbers.map((style) => style.color), everyElement(CodeColors.onDark.number));
    expect(numbers.map((style) => style.fontWeight), [null, FontWeight.bold, null]);
    expect(
      spans.firstWhere((span) => span.text!.contains('bold')).style!.fontWeight,
      FontWeight.bold,
    );
  });

  testWidgets('a compile error is underlined where it is', (tester) async {
    final (controller, _) = await pumpEditor(tester, text: r'x $nope$');
    controller.diagnostics = const [
      Diagnostic(severity: Severity.error, message: 'unknown variable', line: 1, column: 4),
    ];
    final root = controller.buildTextSpan(
      context: tester.element(find.byType(EditableText)),
      withComposing: false,
    );
    final underlined = root.children!.cast<TextSpan>().where(
      (span) => span.style?.decorationStyle == TextDecorationStyle.wavy,
    );
    expect(underlined.map((span) => span.text).join(), 'nope');
  });
}
