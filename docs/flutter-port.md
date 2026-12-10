# Porting Typki to Flutter

Typki moves from Python and Qt to Flutter, so it shares one stack with
minimalist_journal. The Flutter app replaces the Python one in this repository.
Until the last stage the Python app keeps working, so Typki stays usable through
the port.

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
| `lib/platform/` | Talks to the Linux runner: window state and frosted glass. |
| `lib/ui/` | Widgets, theme and look, app state. |
| `linux/runner/` | The GTK runner, with `frost.cc` and `window_channel.cc` taken from the journal. |
| `test/` | The ported pytest suite, plus widget tests. |

CI matches the journal's: format with line length 100, `flutter analyze`,
`flutter test`, then a Linux release build uploaded to the "latest" release that
`install.sh` downloads.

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
| `ui/theme.py` | `ui/themes.dart`, `ui/look.dart` | All 16 themes, plus Cosmic Glass in stage 4. |
| `ui/editor.py`, `editor_field.py` | `ui/editor/` | A Typst editor built on `TextEditingController.buildTextSpan` for highlighting, with an overlay for completion and the existing edit commands. The most work in the UI. |
| `ui/preview.py`, `browser.py` | `ui/` | Shows the SVGs (see the open question). |
| `ui/capture.py`, `global_page.py`, `setup_page.py`, `main_window.py` | `ui/` | Rebuilt as Flutter pages under one shell, like the journal's. |
| `ui/save_queue.py`, `background*.py`, `library_watcher.py` | `ui/app_state.dart` and helpers | Isolates or async replace QThreadPool; `Directory.watch` replaces QFileSystemWatcher. |
| `ui/shortcuts.py` | `ui/keys.dart` | Same `settings.toml` and the same defaults. |
| `launcher.py`, `app.py` | `install.sh`, `main.dart` | The installer puts the launcher entry in place, as the journal's does. The flags `--library`, `--anki-url`, `--fake-anki` and `--diagnose` stay. |

## Stages

Each stage ends with passing CI and a commit you can try.

0. **Toolchain and a spike.** Set up the Flutter project, CI and the pinned
   Typst CLI. Measure how long one CLI compile takes, and check that the chosen
   way of showing SVGs draws a real card correctly (glyphs, clip paths,
   transparent colors).
1. **Core in Dart.** Port everything under `lib/core/`, with the pytest suite
   ported alongside it. There is no UI yet, but `--diagnose` works, which shows
   the whole Anki and render path running end to end.
2. **The app.** Shell, themes, Capture, Browse and Global, setup, the editor,
   the save queue and background re-rendering. At the end of this stage Typki in
   Flutter does everything the Qt version does.
3. **Install and migrate.** `install.sh` from the release, the launcher entry,
   reading the old Qt settings, and the README.
4. **Frosted glass.** The journal's runner code, the Cosmic Glass theme, and the
   frost strength slider (50% to 95% opaque, default 78%).
5. **Cutover.** Delete the Python code, `pyproject.toml` and `uv.lock`.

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

## Open questions

1. **Showing SVGs.** Flutter can't draw SVG on its own. The proposal is the
   `flutter_svg` package, which is maintained alongside Flutter. The other
   option, with no added dependency, is to have Typst also render a PNG for
   display, which doubles the compiles. Stage 0 checks that `flutter_svg` draws
   Typst's output correctly before anything depends on it.
2. **Reading `settings.toml`.** Use a small TOML package, or a small parser for
   the one table of shortcuts Typki reads.
3. **Android.** The journal builds an Android app too. Typki needs desktop Anki
   and the Typst CLI, so the proposal is Linux only.
