---
name: typki
description: Make Anki flashcards with Typki, written in Typst. Use when the user asks for a flashcard, an Anki card, or to remember, memorize or review something later, in any project.
---

# Making flashcards with Typki

Typki writes Anki flashcards in Typst, using the user's own header of macros
and templates. Its `typki` command makes cards from the terminal.

1. Run `typki agent-guide` first, every time, and follow it. It lists the
   user's templates, notation and decks as they are now, the JSON format for
   cards, and how the user likes cards written.
2. Add cards with `typki add --draft`. A draft waits in the Typki app for the
   user to check, edit and save. Leave out `--draft` and save straight to
   Anki only when the user explicitly asks for that ("add it directly",
   "save these to Anki").
3. Check a card with `typki add --check` before adding it when its Typst is
   anything but simple, and fix every error it reports.
4. Ask the user which deck to use when the guide's deck list doesn't make the
   choice obvious.

If `typki` is not found, Typki is not installed: tell the user, and stop.
