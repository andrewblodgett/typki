/// `typki add`: checks a batch of cards, then saves them to Anki, queues them
/// for when Anki is open, or leaves them for review in the app.
library;

import '../core/anki/gateway.dart';
import '../core/card_service.dart';
import '../core/domain/card.dart';
import '../core/domain/preamble.dart';
import '../core/domain/template.dart';
import '../core/library/drafts.dart';
import '../core/render/diagnostics.dart';
import 'card_request.dart';

enum AddMode {
  /// Save to Anki, or queue in the outbox when Anki is closed.
  save,

  /// Leave the card in the review folder for you to look over in the app.
  draft,

  /// Only compile, and report problems.
  check,
}

/// One thing wrong with a card: a compile error in one side, or a problem
/// with the card as a whole when [side] is null.
final class CardProblem {
  const CardProblem(
    this.message, {
    this.side,
    this.file,
    this.line,
    this.column,
    this.hints = const [],
  });

  CardProblem.fromDiagnostic(Diagnostic diagnostic, {required String side})
    : this(
        diagnostic.message,
        side: side,
        file: diagnostic.file,
        line: diagnostic.line,
        column: diagnostic.column,
        hints: diagnostic.hints,
      );

  final String message;

  /// `front` or `back`.
  final String? side;

  /// The library file the error is in, when it is not in the card itself.
  final String? file;
  final int? line;
  final int? column;
  final List<String> hints;

  /// Like `front:2:7: unknown variable: x`, or `header.typ:4:1: ...` for an
  /// error in the header.
  String describe() {
    final place = file ?? side;
    final location = [?place, if (line != null) '$line:$column'].join(':');
    return location.isEmpty ? message : '$location: $message';
  }

  Map<String, Object?> toJson() => {
    'side': side,
    'file': file,
    'line': line,
    'column': column,
    'message': message,
    'hints': hints,
  };
}

/// What happened to one card of the batch.
sealed class CardOutcome {
  const CardOutcome();

  /// Whether the card got where it was asked to go (Anki, the outbox, the
  /// review folder) or, for a check, compiled cleanly.
  bool get ok => true;
}

final class Saved extends CardOutcome {
  const Saved(this.noteId, {required this.created});

  final int noteId;

  /// False when the card replaced an earlier version of itself.
  final bool created;
}

final class Queued extends CardOutcome {
  const Queued(this.sourceId);

  final String sourceId;
}

final class Drafted extends CardOutcome {
  const Drafted(this.sourceId);

  final String sourceId;
}

final class Checked extends CardOutcome {
  const Checked();
}

final class Rejected extends CardOutcome {
  const Rejected(this.problems);

  final List<CardProblem> problems;

  @override
  bool get ok => false;
}

/// Fine on its own, but not saved because another card in the batch was
/// rejected. Fix that card and send the whole batch again.
final class Held extends CardOutcome {
  const Held();

  @override
  bool get ok => false;
}

class CardAdder {
  CardAdder({required this.service, required this.outbox, required this.review});

  final CardService service;
  final DraftFolder outbox;
  final DraftFolder review;

  /// Handles [requests] in order. Every card is checked and compiled before
  /// any is kept, and if one is rejected none are, so sending the fixed batch
  /// again never makes duplicates. Throws [HeaderMissingError] without a
  /// header, and an [AnkiError] other than [AnkiUnavailableError] when what
  /// answers at the Anki address cannot take cards.
  Future<List<CardOutcome>> add(List<CardRequest> requests, AddMode mode) async {
    final preamble = service.library.preamble();
    final templates = templatesFromHeader(preamble.header);
    final drafts = <CardDraft>[];
    final problems = <List<CardProblem>>[];
    for (final request in requests) {
      final (draft, cardProblems) = await _prepare(request, mode, templates, preamble);
      drafts.add(draft);
      problems.add(cardProblems);
    }
    if (problems.any((cardProblems) => cardProblems.isNotEmpty)) {
      return [
        for (final cardProblems in problems)
          cardProblems.isEmpty ? const Held() : Rejected(cardProblems),
      ];
    }
    return switch (mode) {
      AddMode.check => [for (final _ in drafts) const Checked()],
      AddMode.draft => _draft(drafts),
      AddMode.save => _save(drafts),
    };
  }

  Future<(CardDraft, List<CardProblem>)> _prepare(
    CardRequest request,
    AddMode mode,
    List<Template> templates,
    Preamble preamble,
  ) async {
    final problems = <CardProblem>[];
    final deck = request.deck?.trim() ?? '';
    if (deck.isEmpty && mode != AddMode.check) {
      problems.add(const CardProblem('The card has no deck. Give one with "deck" or --deck.'));
    }
    var template = blank;
    if (request.template case final name? when name.isNotEmpty) {
      template = findTemplate(name, templates);
      if (template.name != name) {
        final known = templates.map((known) => known.name).where((known) => known.isNotEmpty);
        problems.add(
          CardProblem(
            'There is no template "$name" in the header. '
            'The templates are: ${known.isEmpty ? 'none' : known.join(', ')}.',
          ),
        );
      }
    }
    if (missingContent(request.front, request.back) case final missing?) {
      problems.add(CardProblem('$missing.'));
    }
    final draft = CardDraft(
      deckName: deck,
      templateName: template.name,
      tags: retagForTemplate(request.tags, template, templates),
      front: request.front,
      back: request.back,
    );
    final cardRender = await service.renderWith(preamble, draft.front, draft.back);
    for (final (side, render) in [('front', cardRender.front), ('back', cardRender.back)]) {
      for (final error in render.errors) {
        problems.add(CardProblem.fromDiagnostic(error, side: side));
      }
    }
    return (draft, problems);
  }

  List<CardOutcome> _draft(List<CardDraft> drafts) {
    for (final draft in drafts) {
      review.put(draft);
    }
    return [for (final draft in drafts) Drafted(draft.sourceId)];
  }

  Future<List<CardOutcome>> _save(List<CardDraft> drafts) async {
    final outcomes = <CardOutcome>[];
    var ankiOpen = true;
    try {
      await service.prepareAnki();
    } on AnkiUnavailableError {
      ankiOpen = false;
    }
    for (final draft in drafts) {
      if (ankiOpen) {
        try {
          final result = await service.save(draft);
          outcomes.add(Saved(result.noteId, created: result.created));
          continue;
        } on DuplicateNoteError {
          outcomes.add(const Rejected([CardProblem('Anki already has a card with this front.')]));
          continue;
        } on AnkiUnavailableError {
          ankiOpen = false;
        }
      }
      outbox.put(draft);
      outcomes.add(Queued(draft.sourceId));
    }
    return outcomes;
  }
}
