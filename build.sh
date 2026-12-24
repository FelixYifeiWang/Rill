#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
config="${1:-release}"
swift build -c "$config"
bin=$(swift build -c "$config" --show-bin-path)
stage=$(mktemp -d)
trap 'if [[ -d "$stage" ]]; then /bin/rm -r "$stage"; fi' EXIT
app="$stage/Rill.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
cp "$bin/Rill" "$app/Contents/MacOS/Rill"
cp Info.plist "$app/Contents/"
if [[ "$config" == release ]]; then
  # Strip only the distributable copy. Keep the SwiftPM product intact for debugging.
  codesign --remove-signature "$app/Contents/MacOS/Rill"
  xcrun strip -S -x "$app/Contents/MacOS/Rill"
fi
icon=.build/Rill.icns
if [[ ! -s "$icon" || Tools/Icon.swift -nt "$icon" ]]; then
  mkdir "$stage/Rill.iconset"
  swift Tools/Icon.swift "$stage/Rill.iconset"
  iconutil -c icns "$stage/Rill.iconset" -o "$stage/Rill.icns"
  mv "$stage/Rill.icns" "$icon"
fi
cp "$icon" "$app/Contents/Resources/"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
# Avoid merging obsolete resources or Finder metadata into a new signed build.
mkdir -p .build/Rill.app
if [[ -d .build/Rill.app/Contents ]]; then
  mv .build/Rill.app/Contents "$stage/previous"
fi
mv "$app/Contents" .build/Rill.app/Contents
codesign --verify .build/Rill.app
