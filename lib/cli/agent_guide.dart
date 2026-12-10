/// `typki agent-guide`: instructions for a coding agent asked to make
/// flashcards, built from the library as it is now, so the templates and
/// notation it lists are always the ones you use.
library;

import '../core/domain/template.dart';

/// The longest header line quoted in the guide; longer ones are cut.
const quotedLineLength = 120;

/// The first line of each top-level `#let` in [header], which is the
/// notation an agent should reuse: `#let RRR = $bb(R)$`.
List<String> headerDefinitions(String header) => [
  for (final match in letDefinition.allMatches(header))
    if (match.group(1)!.isEmpty) _firstLineFrom(header, match.start),
];

String _firstLineFrom(String text, int start) {
  final end = text.indexOf('\n', start);
  final line = text.substring(start, end < 0 ? text.length : end).trimRight();
  return line.length <= quotedLineLength ? line : '${line.substring(0, quotedLineLength)}…';
}

/// The guide. [decks] is null when Anki could not be asked, and
/// [decksProblem] then says why.
String agentGuide({
  required List<Template> templates,
  required List<String> definitions,
  List<String>? decks,
  String? decksProblem,
}) {
  final named = templates.where((template) => template.name.isNotEmpty).toList();
  final sections = [
    _intro,
    _rules,
    _commands,
    _example,
    _templatesSection(named),
    _definitionsSection(definitions),
    _decksSection(decks, decksProblem),
    _typst,
  ];
  return '${sections.join('\n\n')}\n';
}

const _intro = '''
# Making flashcards with Typki

Typki writes Anki flashcards in Typst. Each side of a card is a piece of Typst
compiled together with the user's header (header.typ in their library), so
cards can use the user's own functions and notation.''';

const _rules = r'''
## How to make cards for this user

- Use `--draft` unless the user explicitly asked for cards to be saved
  directly ("add it straight to Anki", "save these"). A draft waits in the
  Typki app, where the user reviews it and saves or discards it.
- Ask the user which deck to use when it isn't obvious from the request or the
  decks listed below. Don't invent a new deck without asking.
- One idea per card. Several small cards beat one long one.
- Write math in Typst, not LaTeX: `$x^2$`, `$frac(a, b)$`, `$sum_(i=1)^n i$`,
  `$RR$`. Prefer the user's own definitions listed below over spelling things
  out.
- Run with `--check` first while you work out the Typst. It compiles the
  cards and reports errors without keeping anything.''';

const _commands = r'''
## Commands

    typki add --draft --json     cards from JSON on stdin, left for review
    typki add --json             cards from JSON on stdin, saved to Anki
    typki add --check --json     compile only and report errors
    typki templates              the header's templates and how to call them
    typki decks                  the user's Anki decks

`typki add` also takes a single card as flags: `--front`, `--back`, `--deck`,
`--tags` (space separated) and `--template`. Prefer `--json`: Typst uses `$`,
`\` and `"`, which fight with shell quoting.

Add `--format json` to any command for machine-readable output. With it,
`typki add` prints `{"ok": ..., "cards": [...]}`, one entry per card in order,
each with a "status" of saved, queued, drafted, checked, rejected or held.

The JSON input is one card or a list of cards. Each card has "front" and
"back" (Typst source), "deck" (required unless checking), and optionally
"tags" (a list of strings) and "template" (a template name, which adds its
tag). In JSON strings a backslash is written `\\`.

Every card in a batch is compiled before any is kept. If one is rejected,
none of the batch is kept (the others are reported as "held"), so fix the
rejected card and send the whole batch again. Errors give the side, line and
column inside that side, like `front:1:9: unknown variable: nope`. When Anki
is closed, saved cards are queued and sent when the Typki app next connects;
that counts as success. The exit code is 0 when every card succeeded.''';

const _example = r'''
## Example

Use a heredoc with a quoted delimiter, so the shell leaves `$` and `\` alone:

    typki add --draft --json <<'CARDS'
    [
      {
        "deck": "Real Analysis",
        "tags": ["compactness"],
        "front": "*Define* a compact subset $K subset RR$.",
        "back": "Every open cover of $K$ has a finite subcover."
      },
      {
        "deck": "Real Analysis",
        "front": "When is a subset of $RR^n$ compact?",
        "back": "Exactly when it is closed and bounded (Heine–Borel)."
      }
    ]
    CARDS''';

String _templatesSection(List<Template> templates) {
  if (templates.isEmpty) {
    return '## Templates\n\nThe header defines no templates, so write each front directly.';
  }
  final lines = [for (final template in templates) '    ${template.front}'];
  return '''
## Templates

Templates are the header's capitalized functions. To use one, set "template"
to its name and write the front as a call, filling every «placeholder»:

${lines.join('\n')}''';
}

String _definitionsSection(List<String> definitions) {
  if (definitions.isEmpty) return '## The header\n\nThe header has no `#let` definitions.';
  return '''
## The header's definitions

Reuse these in cards. They are the first line of each top-level `#let` in
header.typ:

${definitions.map((line) => '    $line').join('\n')}''';
}

String _decksSection(List<String>? decks, String? problem) {
  if (decks == null) {
    return '## Decks\n\nThe decks could not be listed: ${problem ?? 'Anki did not answer'}. '
        'Ask the user which deck to use.';
  }
  return '## Decks\n\n${decks.map((deck) => '    $deck').join('\n')}';
}

const _typst = r'''
## Typst reminders

- Inline math is `$x$`; a display equation has spaces inside: `$ x = 1 $`.
- Bold is `*bold*`, italic is `_italic_`, and `#` starts code: `#emph[text]`.
- Fractions `frac(a, b)` or `a/b`, roots `sqrt(x)`, sets `{1, 2}`, sums
  `sum_(i=1)^n`, integrals `integral_a^b f(x) dif x`, subsets `subset.eq`,
  arrows `->` and `=>`, and `RR`, `NN`, `ZZ`, `QQ`, `CC`.
- Multi-letter names in math need quotes or a function: `"loss"(x)`, or
  `op("rank")`.''';
