#!/usr/bin/env bash
# Builds the release zip of this addon from git HEAD: <folder>/ without dev/, tests/, tools/, docs and dotfiles, and
# the toc without its dev\ lines (development commands are not part of a release). Prints the zip's path.
#   tools/package.sh [out dir]
set -euo pipefail
cd "$(dirname "$0")/.."
TOC="$(ls *.toc | head -1)"; NAME="${TOC%.toc}"
VER="$(sed -n 's/^## Version: *//p' "$TOC" | tr -d '\r')"
OUTDIR="${1:-$(mktemp -d)}"; WORK="$(mktemp -d)"
git archive HEAD | tar -x -C "$WORK"
rm -rf "$WORK"/{dev,tests,tools,docs,.github} "$WORK"/*.md "$WORK"/.gitignore
grep -v -i '^dev[\\/]' "$WORK/$TOC" | grep -v '^# development only' > "$WORK/$TOC.tmp" && mv "$WORK/$TOC.tmp" "$WORK/$TOC"
if grep -qi 'dev[\\/]' "$WORK/$TOC"; then echo "toc still names dev files" >&2; exit 1; fi
mkdir -p "$WORK/pkg/$NAME"; (cd "$WORK" && find . -mindepth 1 -maxdepth 1 ! -name pkg -exec mv {} "pkg/$NAME/" \;)
ZIP="$OUTDIR/$NAME-$VER.zip"; (cd "$WORK/pkg" && zip -qr "$ZIP" "$NAME")
rm -rf "$WORK"; echo "$ZIP"
