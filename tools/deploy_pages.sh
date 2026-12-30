#!/usr/bin/env bash
# Puts build/web on the public page https://sharmi-2021.github.io/survival_game/
# Export the "Web" preset first. The page is replaced about a minute later.
set -euo pipefail
cd "$(dirname "$0")/.."
test -f build/web/index.pck || { echo "Export the Web preset to build/web/index.html first"; exit 1; }
site=$(mktemp -d)
trap 'rm -rf "$site"' EXIT
cp build/web/* "$site/"
touch "$site/.nojekyll"
git -C "$site" init -q -b gh-pages
git -C "$site" config user.name "$(git log -1 --format=%an)"
git -C "$site" config user.email "$(git log -1 --format=%ae)"
git -C "$site" add -A
git -C "$site" commit -qm "Deploy $(git rev-parse --short HEAD)"
# the branch only holds the newest build, so old 45 MB builds do not pile up
git -C "$site" push --force "$(git remote get-url origin)" gh-pages
