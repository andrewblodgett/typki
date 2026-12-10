#!/bin/sh
# Downloads the Typst CLI that Typki is pinned to (tool/typst_version) into .typst/,
# where the tests and a development build find it.
#
#     tool/fetch_typst.sh
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
version=$(cat "$root/tool/typst_version")
target=$root/.typst

if [ -x "$target/typst" ] && "$target/typst" --version | grep -q "^typst $version "; then
  exit 0
fi
mkdir -p "$target"
curl -fsSL "https://github.com/typst/typst/releases/download/v$version/typst-x86_64-unknown-linux-musl.tar.xz" \
  | tar -xJ --strip-components=1 -C "$target"
echo "Typst $version is in $target"
