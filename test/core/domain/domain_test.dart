import 'package:flutter_test/flutter_test.dart';
import 'package:typki/core/domain/card.dart';
import 'package:typki/core/domain/preamble.dart';
import 'package:typki/core/domain/staleness.dart';
import 'package:typki/core/domain/template.dart';

void main() {
  test('the header ends with a newline and its lines are counted', () {
    final preamble = buildPreamble('#set text(size: 12pt)', '');
    expect(preamble.header, '#set text(size: 12pt)\n');
    expect(preamble.lineCount, 2);
    expect(preamble.wrap('card'), '$cardPageSetup#set text(size: 12pt)\ncard');
  });

  test('the preamble hash changes with the header and the fonts', () {
    final base = buildPreamble('a', 'fonts1');
    expect(base.hash, buildPreamble('a\n', 'fonts1').hash);
    expect(base.hash, isNot(buildPreamble('b', 'fonts1').hash));
    expect(base.hash, isNot(buildPreamble('a', 'fonts2').hash));
  });

  test('preamble hashes match the Python app, so cards are not marked stale', () {
    // Computed by typki.domain.preamble.build_preamble in the Python app.
    expect(buildPreamble(defaultHeader, '').hash, 'f7d8d9b8d67e0d6c');
    expect(buildPreamble('#let RRR = \$bb(R)\$\n// é ∫', 'abc').hash, '85bd871c3a28e1bc');
  });

  test('staleness', () {
    bool stale(String hash, String version) => isStale(
      storedPreambleHash: 'h',
      storedRendererVersion: 'v',
      currentPreambleHash: hash,
      currentRendererVersion: version,
    );
    expect(stale('h', 'v'), isFalse);
    expect(stale('h2', 'v'), isTrue);
    expect(stale('h', 'v2'), isTrue);
  });

  test('capitalized header functions are templates', () {
    const header = r'''#set text(size: 12pt)
#let RR = $bb(R)$
#let Theorem(name, statement) = [*Theorem* (#name). #statement]
#let Lemma(body, numbered: true) = [*Lemma.* #body]
#let Qed() = [∎]
#let proof(body) = [_Proof._ #body]
#let vb(x) = math.upright(math.bold(x))
  #let Indented(x) = x
#let Theorem(other) = [duplicate]
''';
    final templates = templatesFromHeader(header);
    expect(templates.map((template) => template.title), ['Blank', 'Theorem', 'Lemma', 'Qed']);
    expect(findTemplate('Theorem', templates).front, '#Theorem[«name»][«statement»]');
    expect(findTemplate('Lemma', templates).front, '#Lemma[«body»]');
    expect(findTemplate('Qed', templates).front, '#Qed()');
    expect(identical(findTemplate('proof', templates), blank), isTrue);
  });

  test('the default header ships Definition and Theorem', () {
    expect(templatesFromHeader(defaultHeader).map((template) => template.name), [
      '',
      'Definition',
      'Theorem',
    ]);
  });

  test('choosing a template swaps its tag', () {
    final templates = templatesFromHeader(defaultHeader);
    final theorem = findTemplate('Theorem', templates);
    final definition = findTemplate('Definition', templates);
    expect(retagForTemplate(['analysis'], theorem, templates), ['analysis', 'Theorem']);
    expect(retagForTemplate(['analysis', 'Theorem'], definition, templates), [
      'analysis',
      'Definition',
    ]);
    expect(retagForTemplate(['Theorem', 'analysis'], theorem, templates), ['analysis', 'Theorem']);
    expect(retagForTemplate(['analysis', 'Definition'], blank, templates), ['analysis']);
    expect(templateForTags(['analysis', 'Theorem'], templates), same(theorem));
    expect(templateForTags(['analysis'], templates), same(blank));
  });

  test('placeholder spans', () {
    const text = '#Definition[«term»][«body»]';
    expect(placeholderSpans(text).map((span) => text.substring(span.$1, span.$2)), [
      '«term»',
      '«body»',
    ]);
  });

  test('parsing tags drops duplicates and keeps their order', () {
    expect(parseTags(' b a  b c '), ['b', 'a', 'c']);
    expect(parseTags('   '), isEmpty);
  });

  test('cards need a front, a back and filled placeholders', () {
    expect(missingContent('', 'answer'), 'The front is empty');
    expect(missingContent('question', '  \n'), 'The back is empty');
    expect(missingContent('#defn[«term»][x]', 'answer'), 'Fill in the «» placeholders');
    expect(missingContent('question', 'answer'), isNull);
  });

  test('source ids are version 4 UUIDs', () {
    final id = newSourceId();
    expect(
      id,
      matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')),
    );
    expect(newSourceId(), isNot(id));
  });
}
