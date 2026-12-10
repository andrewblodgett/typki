#!/bin/sh
# Builds what install.sh downloads: the app, the `typki` command and the pinned
# Typst CLI in one folder, packed as build/release/typki-linux-x64.tar.gz.
#
#     tool/package.sh
#
# Needs Flutter and the Linux build tools (see .github/workflows/ci.yml).
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
out=build/release
package=$out/typki

"$root/tool/fetch_typst.sh"
flutter build linux --release
rm -rf "$out"
mkdir -p "$package/typst-license"
cp -r build/linux/x64/release/bundle/. "$package"
dart compile exe bin/typki.dart -o "$package/typki"
cp .typst/typst "$package/typst"
cp .typst/LICENSE .typst/NOTICE "$package/typst-license/"
cp linux/typki.svg skill/SKILL.md "$package/"
tar -czf "$out/typki-linux-x64.tar.gz" -C "$out" typki
echo "Packed $out/typki-linux-x64.tar.gz"
