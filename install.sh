#!/bin/sh
# Installs or updates Typki on Linux, from the latest build on GitHub:
#
#     curl -fsSL https://raw.githubusercontent.com/andrewblodgett/typki/main/install.sh | sh
#
# and uninstalls it (your library and cards stay) with:
#
#     curl -fsSL https://raw.githubusercontent.com/andrewblodgett/typki/main/install.sh | sh -s -- --uninstall
#
# The app, the `typki` command and the Typst it renders with go in
# ~/.local/share/typki/app. The command is linked into ~/.local/bin, a launcher
# entry puts the app among your applications, and if you use Claude Code, a
# skill teaches it to make cards. The Python version of Typki, if installed,
# is removed. Nothing needs root.
set -eu

repo=andrewblodgett/typki
id=dev.typki.typki
data=${XDG_DATA_HOME:-$HOME/.local/share}
bin=${XDG_BIN_HOME:-$HOME/.local/bin}
app=$data/typki/app
entry=$data/applications/$id.desktop
icon=$data/icons/hicolor/scalable/apps/$id.svg
skill=$HOME/.claude/skills/typki
# For trying a build before it is released: a URL or file:// path to its archive.
download=${TYPKI_DOWNLOAD:-https://github.com/$repo/releases/download/latest/typki-linux-x64.tar.gz}

# The Python version installed itself with uv, under the same command name,
# with a launcher entry of its own.
remove_python_version() {
  if command -v uv >/dev/null 2>&1 && uv tool list 2>/dev/null | grep -q '^typki '; then
    echo "Removing the Python version of Typki..."
    uv tool uninstall typki >/dev/null
  fi
  rm -f "$data/applications/typki.desktop" "$data/icons/hicolor/scalable/apps/typki.svg"
}

uninstall() {
  if [ "$(readlink "$bin/typki" 2>/dev/null)" = "$app/typki" ]; then rm -f "$bin/typki"; fi
  rm -rf "$app" "$skill"
  rm -f "$entry" "$icon"
  update-desktop-database "$data/applications" 2>/dev/null || true
  echo "Typki is uninstalled. Your library (~/typki-library) and your cards in Anki are untouched."
}

if [ "${1:-}" = "--uninstall" ]; then
  uninstall
  exit 0
fi

temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT

echo "Downloading Typki..."
curl -fsSL "$download" -o "$temp/typki.tar.gz"
tar -xzf "$temp/typki.tar.gz" -C "$temp"

remove_python_version

# Swap the whole app at once, so a failed download never leaves half of one.
mkdir -p "$(dirname "$app")"
rm -rf "$app.old"
if [ -d "$app" ]; then mv "$app" "$app.old"; fi
mv "$temp/typki" "$app"
rm -rf "$app.old"

mkdir -p "$bin"
ln -sf "$app/typki" "$bin/typki"

# The launcher entry's name is also how the desktop knows the app's windows,
# so it must be the app's id.
mkdir -p "$(dirname "$icon")" "$(dirname "$entry")"
cp "$app/typki.svg" "$icon"
cat > "$entry" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Typki
Comment=Write Anki flashcards in Typst
Exec="$app/typki-app"
Icon=$id
Terminal=false
Categories=Education;
Keywords=anki;flashcards;typst;cards;
StartupWMClass=$id
DESKTOP
update-desktop-database "$data/applications" 2>/dev/null || true

if [ -d "$HOME/.claude" ]; then
  mkdir -p "$skill"
  cp "$app/SKILL.md" "$skill/SKILL.md"
  skill_note="Claude Code can now make cards: ask it for a flashcard in any project."
else
  skill_note="If you install Claude Code later, run this installer again to teach it to make cards."
fi

echo "Typki is installed. Open it from your applications, or run: typki"
echo "$skill_note"
case ":$PATH:" in
  *":$bin:"*) ;;
  *) echo "Note: $bin is not on your PATH, so the typki command needs its full path: $bin/typki" ;;
esac
