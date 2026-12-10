/// Templates: the capitalized functions in the header, offered when starting a
/// card. A card made from one carries the template's name as a tag, which is how
/// Typki knows the template again when the card is reopened.
library;

/// A spot the writer still has to fill in, like `«term»`.
final placeholderPattern = RegExp(r'«[^«»\n]*»');

/// A `#let` definition at the start of a line: its indent, its name, and its
/// parameter list when it defines a function.
final letDefinition = RegExp(
  r'^([ \t]*)#let\s+([\p{L}_][\p{L}\p{M}\p{N}_-]*)(?:\(([^()]*)\))?\s*=',
  multiLine: true,
  unicode: true,
);

const blankTitle = 'Blank';

class Template {
  const Template({required this.name, required this.front});

  /// The function's name, and the tag cards made from it carry. Empty for
  /// [blank].
  final String name;

  /// What a new card's front starts as: a call with a placeholder for each
  /// positional parameter.
  final String front;

  String get title => name.isEmpty ? blankTitle : name;
}

/// No template: an empty card.
const blank = Template(name: '', front: '');

List<String> positionalParameters(String parameterList) => [
  for (final parameter in parameterList.split(',').map((part) => part.trim()))
    if (parameter.isNotEmpty && !parameter.contains(':') && !parameter.startsWith('..')) parameter,
];

String templateCall(String name, String parameterList) {
  final parameters = positionalParameters(parameterList);
  if (parameters.isEmpty) return '#$name()';
  return '#$name${parameters.map((parameter) => '[«$parameter»]').join()}';
}

bool _isCapitalized(String name) {
  final first = name.substring(0, 1);
  return first != first.toLowerCase() && first == first.toUpperCase();
}

/// [blank], then each top-level `#let` function in [header] whose name starts
/// with a capital letter, in order, the first definition of a name winning.
List<Template> templatesFromHeader(String header) {
  final templates = <String, Template>{};
  for (final match in letDefinition.allMatches(header)) {
    final indent = match.group(1)!;
    final name = match.group(2)!;
    final parameters = match.group(3);
    if (indent.isNotEmpty || parameters == null || !_isCapitalized(name)) continue;
    templates.putIfAbsent(name, () => Template(name: name, front: templateCall(name, parameters)));
  }
  return List.unmodifiable([blank, ...templates.values]);
}

Template findTemplate(String name, List<Template> templates) =>
    templates.firstWhere((template) => template.name == name, orElse: () => blank);

/// The template a card was made from, known by the tag it carries.
Template templateForTags(List<String> tags, List<Template> templates) => templates.firstWhere(
  (template) => template.name.isNotEmpty && tags.contains(template.name),
  orElse: () => blank,
);

/// [tags] with any template's tag replaced by [template]'s, which goes last.
List<String> retagForTemplate(List<String> tags, Template template, List<Template> templates) {
  final templateNames = {
    for (final other in templates)
      if (other.name.isNotEmpty) other.name,
  };
  return List.unmodifiable([
    ...tags.where((tag) => !templateNames.contains(tag)),
    if (template.name.isNotEmpty) template.name,
  ]);
}

/// Where each placeholder is, as (start, end) offsets.
List<(int, int)> placeholderSpans(String text) => [
  for (final match in placeholderPattern.allMatches(text)) (match.start, match.end),
];
