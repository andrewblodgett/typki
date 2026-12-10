import 'package:flutter_test/flutter_test.dart';
import 'package:typki/core/render/typst_cli.dart';
import 'package:typki/core/typst_syntax/catalog.dart';
import 'package:typki/core/typst_syntax/completion.dart';
import 'package:typki/core/typst_syntax/editing.dart';
import 'package:typki/core/typst_syntax/highlight.dart';
import 'package:typki/core/typst_syntax/lexer.dart';

import '../../support.dart';

const header = '#let RR = \$bb(R)\$\n#let defn(term, body) = [*#term.* #body]\n';

List<(Kind, String)> kindsOf(String text) => [
  for (final token in lex(text).tokens) (token.kind, text.substring(token.start, token.end)),
];

(String, int, int) apply(String text, Edit? edit) =>
    (edit!.applyTo(text), edit.selectionStart, edit.selectionEnd);

void main() {
  late Catalog catalog;

  setUpAll(() async => catalog = await queryCatalog(fetchedTypst));

  group('lexer', () {
    test('tracks math, code and markup modes', () {
      const text = r'Let $alpha -> RR$ and #defn[term][body] then #set text(red) tail';
      final lexed = lex(text);
      expect(lexed.modeAt(text.indexOf('alpha')), Mode.math);
      expect(lexed.modeAt(text.indexOf('term')), Mode.markup);
      expect(lexed.modeAt(text.indexOf('red')), Mode.code);
      expect(lexed.modeAt(text.indexOf('tail')), Mode.markup);
    });

    test('classifies Typst constructs', () {
      final tokens = kindsOf(
        '= Title\n*bold* \$frac(a, b)^2\$ // note\n#let x = "s"\nSee <lbl> @ref',
      );
      expect(tokens, contains((Kind.heading, '= Title')));
      expect(tokens, contains((Kind.strong, 'bold')));
      expect(tokens, contains((Kind.function, 'frac')));
      expect(tokens, contains((Kind.mathOperator, '^')));
      expect(tokens, contains((Kind.comment, '// note')));
      expect(tokens, contains((Kind.keyword, '#let')));
      expect(tokens, contains((Kind.string, '"s"')));
      expect(tokens, contains((Kind.label, '<lbl>')));
      expect(tokens, contains((Kind.reference, '@ref')));
    });

    test('keeps symbol variants together and ignores snake_case', () {
      expect(kindsOf(r'$arrow.r.double$'), contains((Kind.mathSymbol, 'arrow.r.double')));
      expect(kindsOf('snake_case_name').any((token) => token.$1 == Kind.emph), isFalse);
    });

    test('survives unterminated input', () {
      for (final text in [r'$x', '#f(', '#[abc', '#let s = "x', '/* open', '```py', '#']) {
        lex(text);
      }
    });

    for (final text in [
      'line one \\',
      r'$a \',
      r'\',
      '#let x = 1²',
      '#f(x²)',
      '#(.²)',
      '#let x = ²\n#f[a \\',
    ]) {
      test('always advances: ${text.replaceAll('\n', r'\n')}', () {
        final lexed = lex(text);
        expect(
          lexed.tokens.every(
            (token) => 0 <= token.start && token.start < token.end && token.end <= text.length,
          ),
          isTrue,
        );
      }, timeout: const Timeout(Duration(seconds: 5)));
    }

    test('a trailing backslash becomes an escape once a character follows', () {
      expect(kindsOf('a \\'), isEmpty);
      expect(kindsOf('a \\\nb'), contains((Kind.escape, '\\\n')));
    });

    test('deep nesting does not crash it', () {
      final text = '#f(' * 3000;
      final lexed = lex(text);
      expect(lexed.modeAt(text.length), Mode.markup);
      expect(lexed.tokens.first, const Token(0, 1, Kind.function));
    });

    test('styled ranges know their enclosing spans', () {
      const text = '= Title \$x\$\n*bold #f[*inner*] \$y\$* plain \$z\$';
      final ranges = styledRanges(lex(text).tokens);
      final math = {
        for (final range in ranges)
          if (range.kind == Kind.mathText) text.substring(range.start, range.end): range.enclosing,
      };
      expect(math, {
        'x': {Kind.heading},
        'y': {Kind.strong},
        'z': <Kind>{},
      });
      expect(ranges.first, const StyledRange(0, 11, Kind.heading));
    });
  });

  group('catalog', () {
    test('lists symbols with their variants', () {
      final arrow = catalog.module('sym')['arrow']!;
      expect(arrow.glyph, '→');
      expect(arrow.variants, contains(('r.double', '⇒')));
      expect(catalog.module('math')['frac']!.callable, isTrue);
    });

    test('decodes escaped variant glyphs', () {
      expect(parseVariants(r'symbol(("r", "\u{2192}"))'), [('r', '→')]);
    });

    test('a Typst that does not run gives an empty catalog', () async {
      final empty = await queryCatalog(const TypstCli('/nonexistent/typst'));
      expect(empty.modules, isEmpty);
    });
  });

  group('completion', () {
    test('offers math functions with parentheses', () {
      final result = complete(r'$fr', 3, catalog)!;
      final frac = result.items.firstWhere((item) => item.label == 'frac');
      expect((result.replaceStart, frac.insert, frac.cursorOffset), (1, 'frac()', 5));
    });

    test('needs two letters in math unless asked for', () {
      expect(complete(r'$a', 2, catalog), isNull);
      expect(complete(r'$a', 2, catalog, explicit: true), isNotNull);
    });

    test('symbol variants complete after a dot', () {
      final result = complete(r'$arrow.r.do', 11, catalog)!;
      expect(result.replaceStart, 7);
      expect(result.items.take(3).map((item) => item.label), [
        'r.dotted',
        'r.double',
        'r.double.bar',
      ]);
      expect(result.items[1].detail, '⇒');
    });

    test('after a hash, the header definitions come first', () {
      final result = complete('#', 1, catalog, header: header)!;
      expect(result.items.take(2).map((item) => item.label).toSet(), {'RR', 'defn'});
      expect(result.items.firstWhere((item) => item.label == 'defn').detail, '(term, body)');
    });

    test('module members complete in code', () {
      expect(complete('#calc.po', 8, catalog)!.items.first.insert, 'pow()');
    });

    test('plain markup does not complete', () {
      expect(complete('some te', 7, catalog), isNull);
    });

    test('a fully typed symbol closes completion', () {
      expect(complete(r'$alpha', 6, catalog), isNull);
    });

    test('header definitions include values and functions', () {
      expect(
        {for (final item in headerDefinitions(header)) item.label: item.kind},
        {'RR': 'variable', 'defn': 'function'},
      );
    });

    test('keywords complete with a minimal catalog', () {
      const minimal = Catalog({
        'std': {'text': Entry('text', 'function')},
      });
      expect(complete('#le', 3, minimal)!.items.first.insert, 'let ');
    });

    test('nothing completes inside strings, comments or raw text', () {
      for (final text in ['#text("hel', r'$x // al', '#let a = 1 /* te', '``` te']) {
        expect(complete(text, text.length, catalog, explicit: true), isNull, reason: text);
      }
      const closed = '#f("a", ca';
      expect(complete(closed, closed.length, catalog, explicit: true), isNotNull);
    });
  });

  group('editing', () {
    test('brackets and dollars close themselves', () {
      expect(apply('', typeCharacter('', 0, 0, '(', Mode.markup)), ('()', 1, 1));
      expect(apply('', typeCharacter('', 0, 0, r'$', Mode.markup)), (r'$$', 1, 1));
      expect(apply('a ', typeCharacter('a ', 2, 2, '[', Mode.markup)), ('a []', 3, 3));
    });

    test('no closing before words or after a backslash', () {
      expect(typeCharacter('x', 0, 0, '(', Mode.markup), isNull);
      expect(typeCharacter(r'\', 1, 1, r'$', Mode.markup), isNull);
      expect(typeCharacter('', 0, 0, '"', Mode.markup), isNull);
    });

    test('closers type over existing closers', () {
      expect(apply('()', typeCharacter('()', 1, 1, ')', Mode.code)), ('()', 2, 2));
      expect(apply(r'$x$', typeCharacter(r'$x$', 2, 2, r'$', Mode.math)), (r'$x$', 3, 3));
    });

    test('a selection gets wrapped', () {
      expect(apply('word', typeCharacter('word', 0, 4, r'$', Mode.markup)), (r'$word$', 1, 5));
      expect(apply('word', typeCharacter('word', 0, 4, '*', Mode.markup)), ('*word*', 1, 5));
    });

    test('backspace removes an empty pair', () {
      expect(apply('a()', deleteBackward('a()', 2, 2)), ('a', 1, 1));
      expect(deleteBackward('a(x)', 2, 2), isNull);
    });

    test('enter keeps the indent and splits brackets', () {
      expect(apply('  x', insertNewline('  x', 3, 3)), ('  x\n  ', 6, 6));
      expect(apply('f[]', insertNewline('f[]', 2, 2)), ('f[\n  \n]', 5, 5));
    });

    test('toggling a comment round-trips', () {
      const text = 'a\n  b\n';
      final commented = apply(text, toggleLineComment(text, 0, 4)).$1;
      expect(commented, '// a\n//   b\n');
      expect(apply(commented, toggleLineComment(commented, 0, 8)).$1, text);
    });

    test('moving and duplicating lines', () {
      expect(apply('a\nb\nc', moveLines('a\nb\nc', 2, 2, upward: true)), ('b\na\nc', 0, 0));
      expect(apply('a\nb\nc', moveLines('a\nb\nc', 2, 2, upward: false)), ('a\nc\nb', 4, 4));
      expect(moveLines('a\nb', 0, 0, upward: true), isNull);
      expect(apply('a\nb\nc', moveLines('a\nb\nc', 2, 4, upward: false)), ('a\nc\nb', 4, 5));
      expect(apply('a\nb', duplicateLines('a\nb', 0, 0, upward: false)), ('a\na\nb', 2, 2));
    });

    test('deleting and selecting lines', () {
      expect(apply('a\nbc\nd', deleteLines('a\nbc\nd', 3, 3)).$1, 'a\nd');
      expect(apply('a\nb', deleteLines('a\nb', 2, 2)).$1, 'a');
      expect(selectLines('a\nb\nc', 0, 0), (0, 2));
      expect(selectLines('a\nb\nc', 0, 2), (0, 4));
    });

    test('indent, outdent and smart home', () {
      expect(apply('a\nb', indentLines('a\nb', 0, 3)).$1, '  a\n  b');
      expect(apply('  a\n b', outdentLines('  a\n b', 0, 6)).$1, 'a\nb');
      expect(smartHome('  abc', 4), 2);
      expect(smartHome('  abc', 2), 0);
    });
  });
}
