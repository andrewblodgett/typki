# typki

## why
I had claude make this for me to harness the power of two great pieces of software. Anki, the king of spaced review flashcards, has an incredible algorithm for helping me memorize stuff for eternity. It has atrocious UI though, and the majority of the stuff I want to remember is math/physics stuff that is a pain to type out in LaTeX, especially at in-class speeds. I also am very opinionated about how things should be typeset, and the default MathJAX stuff that goes on in Anki is not very fun. Typst is basically just LaTeX but actually pleasant to use and much faster and better in every way, but lacks support in Anki because of its novelty.

There are already a couple projects out there that integrate typst into anki, but none of them were exactly what I wanted; they aim more for converting your notes into flashcards. I don't take notes though in the traditional sense, I only write down the most important things and save them as spaced review flashcards so that I'll remember them forever, and I wanted software to facilitate that. But luckily tokens are cheap, so claude cooked up this little app where you can do all your flashcards directly in typst and it will save them as SVG into your anki deck. 

If this seems useful to you, here's all the claudeslop for your agent to help you set it up:

## Installing

Typki runs on Linux. You'll also need [Anki](https://apps.ankiweb.net) (the desktop app).

Install or update Typki with:

```sh
curl -fsSL https://raw.githubusercontent.com/andrewblodgett/typki/main/install.sh | sh
```

This installs the app, the `typki` command, and the version of [Typst](https://typst.app) Typki renders with, all in `~/.local/share/typki/app`, and adds Typki to your app launcher. If you use Claude Code, it also installs a skill so you can ask Claude for flashcards (see below). If you had the older Python version of Typki, the installer replaces it; your library, settings and cards carry over. Nothing needs root.

To uninstall (your library and your cards in Anki stay):

```sh
curl -fsSL https://raw.githubusercontent.com/andrewblodgett/typki/main/install.sh | sh -s -- --uninstall
```

### For development

Typki is a Flutter app. With [Flutter](https://docs.flutter.dev/get-started/install/linux) and its Linux build tools installed:

```sh
git clone https://github.com/andrewblodgett/typki.git
cd typki
tool/fetch_typst.sh
flutter run -d linux
```

`tool/fetch_typst.sh` downloads the pinned Typst into `.typst/`, where the app and the tests look for it. Run the tests with `flutter test`, and the command line with `dart run bin/typki.dart`. `tool/package.sh` builds the same package the installer downloads.

## Setting up

**Connect to Anki.** Typki talks to Anki through the AnkiConnect add-on. In Anki, choose **Tools → Add-ons → Get Add-ons…**, enter `2055492159`, and restart Anki. On first launch, Typki walks you through this and connects automatically once Anki is running. Keep Anki open while you use Typki. If it's closed, cards are queued and sent once Anki is back.

**Your library.** Typki keeps its files in `~/typki-library`:

- `header.typ` is the Typst header added to every card: page setup, fonts, and your own macros. Cards are sized to their content on a transparent page unless the header's own `#set page` says otherwise. Edit it in the **Global** tab. When you leave that tab, your existing cards are re-rendered with the new header in the background.
- `fonts/` is for extra fonts your cards use.

To keep the library somewhere else (for example a synced folder), run `typki --library /path/to/folder` once; Typki remembers it.

**Look.** Typki looks like the rest of COSMIC, and follows its settings as you change them: colors, blur and transparency, fonts and density. Choose a theme of its own instead, or a different text size, under Settings (Ctrl+,). Its window and widgets are [cosmic_kit](packages/cosmic_kit)'s, a package my desktop apps share.

**Templates.** Any function in the header whose name starts with a capital letter, like `#let Theorem(name, statement) = ...`, shows up in the template menu. Lowercase functions stay plain helpers.

**If cards look wrong.** `typki --diagnose` prints your header and how your most recent cards are stored in Anki, which is the first thing to look at (and to paste into a bug report).

**Trying it without Anki.** `typki --fake-anki` runs against a temporary in-memory Anki, so you can try everything without touching your real collection.

## Making cards with coding agents

You can ask a coding agent to make flashcards for you ("make a flashcard for the spectral theorem"). Agents use the `typki` command: `typki agent-guide` prints everything an agent needs, including your templates, your header's notation and your decks, so the cards match the ones you write yourself.

By default an agent drafts its cards rather than saving them. Drafts show up in the app's status bar as "cards to review": open one, fix what you like, then **Save** or **Discard**. Tell the agent to "add it directly" when you want it to skip the review.

With Claude Code, the installer adds a skill that does this for you in any project. With other agents, tell them to run `typki agent-guide`.

