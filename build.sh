#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
config="${1:-release}"
swift build -c "$config"
bin=$(swift build -c "$config" --show-bin-path)
stage=$(mktemp -d)
trap 'if [[ -d "$stage" ]]; then /bin/rm -r "$stage"; fi' EXIT
app="$stage/Rill.app"
mkdir -p "$app/Contents/"{MacOS,Resources} .build/Rill.iconset
cp "$bin/Rill" "$app/Contents/MacOS/Rill"
cp Info.plist "$app/Contents/"
bash Tools/art.sh
cp .build/Examples/* "$app/Contents/Resources/"
swift Tools/Icon.swift .build/Rill.iconset
iconutil -c icns .build/Rill.iconset -o "$app/Contents/Resources/Rill.icns"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
mkdir -p .build/Rill.app
ditto "$app/Contents" .build/Rill.app/Contents
codesign --verify .build/Rill.app
