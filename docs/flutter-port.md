# Porting Typki to Flutter

Typki moved from Python and Qt to Flutter, so it shares one stack with
minimalist_journal. The port is finished: the Python app was deleted in stage 6,
and this document stays as the record of what was decided and why. Mentions of
Python files below refer to the code as it was before the port; it is in the
repository's history.

## Decisions

**Typst runs as the official `typst` CLI.** Dart has no binding like the
`typst` Python package, and linking Typst's Rust crate would add Rust and cargo
to the build. The CLI is pinned to the version the Python app uses today
(0.15.0). `install.sh` downloads it next to the app, and CI downloads the same
version for tests. The app compiles a card with `typst compile - <out>.svg
--root <library> --font-path <library>/fonts --ignore-system-fonts`, sending the
source on stdin. The symbol catalog for completion comes from `typst query`, the
same way it does now.

**Project layout follows minimalist_journal.**

| Folder | Contents |
| --- | --- |
| `lib/core/` | Pure Dart with no Flutter imports: Anki, domain, library, render, rerender, Typst syntax. Tested with plain `dart test`-style unit tests. |
| `packages/cosmic_kit/` | The look, widgets and window my desktop apps share, with the native code for frosted glass. |
| `lib/ui/` | Widgets, theme and look, app state. |
| `linux/runner/` | Names the window for `cosmic_kit`'s runner. |
| `bin/typki.dart` | The command-line tool for agents and scripts (see below). Pure Dart, built with `dart compile exe`. |
| `test/` | The ported pytest suite, plus widget tests. |

CI matches the journal's: format with line length 100, `flutter analyze`,
`flutter test`, then a Linux release build uploaded to the "latest" release that
`install.sh` downloads.

## What stage 0 found

- **The CLI makes the same cards.** For the same source and header, `typst
  compile` 0.15.0 writes an SVG byte-for-byte identical to the Python
  package's.
- **It is fast.** One compile, process start included, takes about 11 ms, so a
  process per compile needs no workarounds, even for re-rendering a whole deck.
- **Pages and errors.** `--pages 1` keeps the first page, as the Python app
  does. `--diagnostic-format short` gives one line per message
  (`<stdin>:17:4: error: expected expression`), which is easy to parse.
- **flutter_svg draws cards correctly.** It handles glyphs drawn with `<use>`,
  boxes, fractions and translucent colors, and matches librsvg's rendering of
  the same card. Unlike Qt it reads `#rrggbbaa` colors itself, so
  `svg_for_display`'s alpha workaround is not ported; the theme's ink goes in
  through `SvgTheme(currentColor: ...)`.
- **Both programs build.** `flutter build linux` and `dart compile exe
  bin/typki.dart` both succeed, and the command finds the Typst binary installed
  beside it.

## Making cards from coding agents

You should be able to tell any coding agent "make a flashcard for this" and
have it just work. Agents work through a shell, so Typki gets a command line
built on the same `lib/core` code as the app.

**Two executables.** A Flutter Linux binary starts GTK before any Dart runs, so
it can't serve as a command-line tool in a terminal with no display. The
command line is therefore a separate pure-Dart program, `bin/typki.dart`, built
with `dart compile exe`. This is why `lib/core` must never import Flutter.
`install.sh` puts it at `~/.local/bin/typki`. Running `typki` with no
subcommand opens the app, and the flags `--library`, `--anki-url`,
`--fake-anki` and `--diagnose` behave as they do today.

**Commands.**

| Command | What it does |
| --- | --- |
| `typki add` | Renders a card with your header and saves it to Anki. If Anki is closed, it queues the card in the app's outbox. |
| `typki add --draft` | Renders the card and leaves it for your review in the app instead of saving it. |
| `typki add --check` | Renders only, saves nothing, and reports errors. Lets an agent iterate on its Typst. |
| `typki decks` | Lists your decks. |
| `typki templates` | Lists your header's templates, each with its call shape, e.g. `#Theorem[«name»][«statement»]`. |
| `typki agent-guide` | Prints the instructions for agents (below). |

`typki add` takes `--front`, `--back`, `--deck`, `--tags` and `--template`.
Shell quoting fights with Typst (`$`, `\`, `"`), so it also reads a JSON card,
or a list of cards, from stdin with `--json`. The guide teaches agents to send
JSON through a heredoc with a quoted delimiter. Each card is rendered before
anything is saved. If a side fails to compile, that card is not saved, and the
errors are printed with line and column numbers inside that side, the same
messages the app shows under its editors. The exit code is nonzero. With
`--format json` the result (note id, queued or drafted, or errors) is
machine-readable. A template adds its tag, exactly as choosing it in the app
does, so the app recognizes the card's template when you open it later.

**Drafts for review.** `--draft` writes the card into a review folder beside
the outbox. The app watches that folder. A status bar button reads "3 cards to
review" and opens each card in Capture, where you edit it and save it or
discard it. Agents draft by default: they save straight to Anki only when you
say so ("add it directly", "save these to Anki"). The command itself saves
unless given `--draft`, because a script or a person at the terminal usually
means to save; the default for agents lives in the guide and the skill.

**The agent guide.** `typki agent-guide` prints instructions built from your
setup at that moment, so they are always current:

- the commands and the JSON format, with one worked example;
- your templates and the macros in `header.typ`, so agents use your
  notation (your `RRR` rather than `bb(R)`, for example);
- your decks, when Anki is reachable;
- how you like cards written: one idea per card, Typst math rather than LaTeX
  (`$x^2$`, `frac(a, b)`, `RR`), and check first with `--check`;
- to use `--draft` unless you asked for the card to be saved directly, and to
  ask you for the deck when none is obvious.

`typki --help` points to it, so an agent that has never heard of Typki finds it
on its own.

**The Claude Code skill.** `install.sh` also writes
`~/.claude/skills/typki/SKILL.md`. Its description tells Claude Code to use it
when you ask for a flashcard, an Anki card, or to remember something for later
review, in any project. The skill itself stays short: it says to always add
cards with `--draft` unless you explicitly asked to save them directly, then to
run `typki agent-guide` and follow it. The real instructions then always match your
installed version and your header. Uninstalling removes the skill too.

## What must not change

Existing cards and libraries have to keep working. This is the compatibility
contract:

- **The Anki note type.** "Typki Card" keeps its fields (Front, Back, FrontSrc,
  BackSrc, SourceId, PreambleHash, RendererVersion), its template and its CSS.
- **The library.** `~/typki-library`, with `header.typ`, `fonts/` and
  `settings.toml` (shortcuts), keeps its layout.
- **The preamble hash.** Same format version, same inputs, so cards aren't
  marked stale for no reason.
- **Drafts and the outbox.** They live in `~/.local/share/typki/typki`, where
  Qt put them. The Flutter app reads and writes the same folder, so cards queued
  while Anki was closed are not lost.
- **Settings.** The library path and theme are in Qt's
  `~/.config/typki/typki.conf`. On first run the Flutter app reads them once and
  moves them into its own settings file.

One thing changes on purpose. The RendererVersion field becomes
`typst-cli-0.15.0+typki-N` instead of `typst-py-0.15.0+typki-3`, so every card
is re-rendered once in the background after the switch. That is harmless, and it
proves the new pipeline on your real cards.

## How each part maps

| Python | Dart | Notes |
| --- | --- | --- |
| `domain/` (card, preamble, template, staleness) | `core/domain/` | Direct port. |
| `library/` (store, drafts, draft folder) | `core/library/` | Direct port, including atomic writes. |
| `typst_syntax/` (lexer, highlight, editing, completion, catalog) | `core/typst_syntax/` | Direct port. The largest pure-logic piece (about 1,000 lines) and the best tested. |
| `render/compiler.py` | `core/render/compiler.dart` | Spawns the CLI. Compiles stay serialized, as with today's lock. |
| `render/diagnostics.py` | `core/render/diagnostics.dart` | Rewritten for the CLI's `--diagnostic-format short` output; the line offsets into the preamble stay the same. |
| `render/svg_postprocess.py`, `plain_text.py` | `core/render/` | Direct port. |
| `anki/` (gateway, AnkiConnect, note type, search) | `core/anki/` | `dart:io` HttpClient, no package needed. |
| `anki/fake_anki.py` | `core/anki/fake_anki.dart` | A `dart:io` HttpServer, used by tests and `--fake-anki`. |
| `card_service.py`, `rerender/`, `diagnose.py` | `core/` | Direct port. |
| `ui/theme.py` | `ui/themes.dart`, `ui/look.dart` | All 16 themes, plus Cosmic Glass in stage 5. |
| `ui/editor.py`, `editor_field.py` | `ui/editor/` | A Typst editor built on `TextEditingController.buildTextSpan` for highlighting, with an overlay for completion and the existing edit commands. The most work in the UI. |
| `ui/preview.py`, `browser.py` | `ui/` | Shows the SVGs (see the open question). |
| `ui/capture.py`, `global_page.py`, `setup_page.py`, `main_window.py` | `ui/` | Rebuilt as Flutter pages under one shell, like the journal's. |
| `ui/save_queue.py`, `background*.py`, `library_watcher.py` | `ui/app_state.dart` and helpers | Isolates or async replace QThreadPool; `Directory.watch` replaces QFileSystemWatcher. |
| `ui/shortcuts.py` | `ui/keys.dart` | Same `settings.toml` and the same defaults. |
| `launcher.py`, `app.py` | `install.sh`, `main.dart` | The installer puts the launcher entry in place, as the journal's does. The flags `--library`, `--anki-url`, `--fake-anki` and `--diagnose` stay. |

## Stages

Each stage ends with passing CI and a commit you can try.

0. **Toolchain and a spike.** Set up the Flutter project, CI and the pinned
   Typst CLI, and check that `bin/typki.dart` compiles with `dart compile exe`
   next to the Flutter build. Measure how long one CLI compile takes, and check that the chosen
   way of showing SVGs draws a real card correctly (glyphs, clip paths,
   transparent colors).
1. **Core in Dart.** Port everything under `lib/core/`, with the pytest suite
   ported alongside it. There is no UI yet, but `--diagnose` works, which shows
   the whole Anki and render path running end to end.
   Done: the command finds the library the way the Qt app did (`--library`,
   then `library_path` in `typki.conf`, then `~/typki-library`) but never
   writes settings, since agents run it and should not move the library.
2. **The command line for agents.** `bin/typki.dart` with `add` (including
   `--check`, `--draft` and `--json`), `decks`, `templates` and
   `agent-guide`, tested against the fake AnkiConnect. Agents can make cards
   from here on, even before the Flutter app exists, because the Qt app reads
   the same library and Anki. Only reviewing `--draft` cards waits for stage 3,
   since the Qt app has no review button.
   Done. The commands live in `lib/cli`, which like `lib/core` never imports
   Flutter. A few details settled while building it. A batch is all or
   nothing: if any card is rejected, none is kept and the rest are reported
   as "held", so sending the fixed batch again cannot make duplicates (a
   duplicate front found while saving is the one exception, since Anki only
   reports it then). Drafts go in `review/` beside `outbox/`. The exit codes
   are 0 for success (queued counts), 1 when a card or the command failed,
   64 for a usage mistake, and 69 when a command needs Anki and it is closed.
   The command line makes or repairs the note type before saving, as the app
   does when it connects, but never makes the library itself.
3. **The app.** Shell, themes, Capture, Browse and Global, setup, the editor,
   the save queue, background re-rendering, and the review button for agent
   drafts. At the end of this stage Typki in Flutter does everything the Qt
   version does.
   Done. The app is built on the widgets layer alone, without Material, like
   the journal. What each page does lives in a session class
   (`capture_session.dart`, `browse_session.dart`, `global_session.dart`,
   joined by `app_state.dart`), so the Qt smoke tests are ported against those
   in `test/ui/app_state_test.dart` without driving widgets. Details settled
   along the way:
   A card an agent drafted opens for review and never saves itself. Save sends
   it to Anki and takes it out of `review/`, Discard deletes it, and either one
   moves on to the next draft. Edits made while reviewing are written back to
   `review/`, so a restart reopens the card still under review.
   The save queue writes each card to the outbox before sending it, rather than
   only when Anki is closed. That is what keeps a card safe if the app is
   closed mid-save, because Flutter on Linux has no window-close hook until the
   journal's runner code arrives in stage 5.
   The app keeps its own settings (library, theme, whether Anki has answered
   once) in `~/.config/typki/settings.json`, read on first run from the Qt
   app's `typki.conf`. This pulls part of stage 4 forward.
4. **Install and migrate.** `install.sh` from the release, installing both
   executables, the launcher entry and the Claude Code skill, reading the old
   Qt settings, and the README.
   Done. `tool/package.sh` packs the app (renamed `typki-app`, so the command
   can be `typki`), the command, the pinned Typst with its license, the icon
   and the skill into `typki-linux-x64.tar.gz`. CI builds it on every push and
   publishes it as the "latest" release from main, as the journal does. The
   installer swaps the whole app folder at once, links `~/.local/bin/typki`,
   writes the launcher entry under the app id `dev.typki.typki`, and copies the
   skill when `~/.claude` exists. It uninstalls the Python version through uv
   and removes its launcher entry. `--uninstall` removes everything it
   installed and leaves the library, settings and drafts. `typki` with no
   command opens the app beside it, passing on `--library`, `--anki-url` and
   `--fake-anki`. Since the release comes from main, the one-line install
   works once this branch is merged.
5. **Frosted glass.** The journal's runner code, the Cosmic Glass theme, and the
   frost strength slider (50% to 95% opaque, default 78%).
   Done. The runner is the journal's: the window is bare (no title bar from
   the desktop, a transparent background, drawn with Skia), the app draws its
   own frame, rounded corners and window buttons, and the top bar moves the
   window. `frost.cc` asks the compositor to blur through
   `ext-background-effect-v1`, which COSMIC and KWin offer; elsewhere,
   including X11, Cosmic Glass is simply an opaque dark theme and "Frost
   strength…" in the menu says it needs a desktop that blurs. While frosted,
   the window's background takes the chosen opacity and editors and cards are
   a faint white pane over it, while menus and dialogs stay opaque so they read
   over anything. The slider shows how much of the desktop shows through (5%
   to 50%, 22% by default), which is one minus the stored opacity. Closing the
   window from the desktop now saves first, as Quit does, through the window
   channel's close request.
   All of this has since moved to `cosmic_kit`, and the look now comes from
   COSMIC's settings.
6. **Cutover.** Delete the Python code, `pyproject.toml` and `uv.lock`.
   Done, along with the pytest suite (ported in earlier stages) and the
   stage 0 spike. The compatibility contract above still holds: the installer
   removes a Python install it finds, and the app reads what the Qt app left
   (`typki.conf`, drafts, the outbox), so anyone updating from it keeps
   everything. Cosmic Glass became the default theme here too.

## Risks

- **Compile latency.** A CLI process per compile adds startup time. For the
  live preview, debouncing hides it. For re-rendering a whole deck, many cards
  can be compiled as one multi-page document and split by page, if stage 0
  shows it's needed.
- **The editor.** Flutter has no ready-made code editor widget. The journal's
  `line_editing.dart` shows the pattern, and the editing logic already lives in
  pure functions (`typst_syntax/editing.py`) that port directly. What has to be
  built is the widget layer: highlighting, the completion popup and bracket
  matching.

## Settled questions

1. **Showing SVGs.** Flutter can't draw SVG on its own, so the app uses the
   `flutter_svg` package, which is maintained alongside Flutter. Stage 0 checks
   that it draws Typst's output correctly before anything depends on it. If it
   doesn't, the fallback is having Typst also render a PNG for display.
2. **Reading `settings.toml`.** A small parser for the one table of shortcuts
   Typki reads, rather than a package.
3. **Platforms.** Linux only. Typki needs desktop Anki and the Typst CLI, so
   there is no Android build.
