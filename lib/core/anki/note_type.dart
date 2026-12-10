/// The "Typki Card" note type every card is stored as. Changing anything here
/// changes what existing collections are checked against, so it matches the
/// Python app exactly.
library;

const noteTypeName = 'Typki Card';
const frontField = 'Front';
const backField = 'Back';
const frontSourceField = 'FrontSrc';
const backSourceField = 'BackSrc';
const sourceIdField = 'SourceId';
const preambleHashField = 'PreambleHash';
const rendererVersionField = 'RendererVersion';
const fieldNames = [
  frontField,
  backField,
  frontSourceField,
  backSourceField,
  sourceIdField,
  preambleHashField,
  rendererVersionField,
];
const cardTemplateName = 'Card 1';
const cardTemplate = {'Front': '{{Front}}', 'Back': '{{FrontSide}}\n<hr id=answer>\n{{Back}}'};

const cardCss = '''.card {
  font-family: sans-serif;
  text-align: center;
  color: black;
  background-color: white;
}
.nightMode.card, .night_mode .card {
  color: white;
  background-color: #2f2f31;
}
.card svg {
  display: block;
  margin: 0 auto;
  max-width: 100%;
  height: auto;
}
hr#answer {
  margin: 1em 0;
}
''';

final class NoteTypeHealth {
  const NoteTypeHealth({
    required this.exists,
    this.missingFields = const [],
    this.templatesDiffer = false,
    this.stylingDiffers = false,
  });

  final bool exists;
  final List<String> missingFields;
  final bool templatesDiffer;
  final bool stylingDiffers;

  bool get healthy => exists && missingFields.isEmpty && !templatesDiffer && !stylingDiffers;
}

NoteTypeHealth diagnoseNoteType({
  required List<String> modelNames,
  required List<String> modelFieldNames,
  required Map<String, Map<String, String>> templates,
  required String styling,
}) {
  if (!modelNames.contains(noteTypeName)) return const NoteTypeHealth(exists: false);
  final card = templates[cardTemplateName] ?? const {};
  return NoteTypeHealth(
    exists: true,
    missingFields: [
      for (final name in fieldNames)
        if (!modelFieldNames.contains(name)) name,
    ],
    templatesDiffer: cardTemplate.entries.any(
      (side) => (card[side.key] ?? '').trim() != side.value,
    ),
    stylingDiffers: styling.trim() != cardCss.trim(),
  );
}
