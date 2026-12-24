#!/bin/bash
# Exercise the installer using only a new temporary destination.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(mktemp -d)
trap 'if [[ -d "$root" ]]; then /bin/rm -r "$root"; fi' EXIT
export RILL_INSTALL_DIR="$root/isolated install"
app="$RILL_INSTALL_DIR/Rill.app"
./install.sh
test -x "$app/Contents/MacOS/Rill"
test -s "$app/Contents/Resources/Rill.icns"
test "$(find "$app/Contents/Resources" -type f ! -name Rill.icns -print -quit)" = ""
codesign --verify --deep --strict "$app"
touch "$app/old-build-marker"
./install.sh
test ! -e "$app/old-build-marker"
codesign --verify --strict "$app"
mv "$app" "$RILL_INSTALL_DIR/Verified.app"
mkdir "$app"
touch "$app/unrelated-file"
if ./install.sh; then
  echo "Installer accepted an unrelated directory" >&2
  exit 1
fi
test -f "$app/unrelated-file"
echo "Install, replacement and refusal checks passed"
