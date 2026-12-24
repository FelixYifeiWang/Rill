#!/bin/bash
# Build and install without launching a GUI, suitable for unattended use.
set -euo pipefail
cd "$(dirname "$0")"
destination="${RILL_INSTALL_DIR:-$HOME/Applications}"
app="$destination/Rill.app"
if [[ "$(uname -s)" != Darwin ]] || (( $(sw_vers -productVersion | cut -d. -f1) < 15 )); then
  echo "Rill requires macOS 15 or later." >&2
  exit 1
fi
if [[ ! -x /opt/homebrew/bin/ffmpeg ]]; then
  echo "Missing /opt/homebrew/bin/ffmpeg. Install it with /opt/homebrew/bin/brew install ffmpeg." >&2
  exit 1
fi
if [[ -L "$app" ]] || { [[ -e "$app" ]] && [[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist" 2>/dev/null)" != local.felix.rill ]]; }; then
  echo "Refusing to replace an unrelated item at $app." >&2
  exit 1
fi
if ps -ax -o comm= | grep -Fx "$app/Contents/MacOS/Rill" >/dev/null; then
  echo "Rill is running. Export any edits, quit Rill, then rerun this installer." >&2
  exit 1
fi
./build.sh
mkdir -p "$destination"
stage=$(mktemp -d "$destination/.rill-install.XXXXXXXX")
trap 'if [[ -d "$stage" ]]; then /bin/rm -r "$stage"; fi' EXIT
mkdir "$stage/Rill.app"
# Copy only Contents so Finder metadata from cloud-synced checkouts stays behind.
ditto .build/Rill.app/Contents "$stage/Rill.app/Contents"
codesign --verify --strict --deep "$stage/Rill.app"
if [[ -e "$app" ]]; then
  xcrun swift - "$app" "$stage/Rill.app" <<'SWIFT'
import Foundation
let old = URL(fileURLWithPath: CommandLine.arguments[1])
let new = URL(fileURLWithPath: CommandLine.arguments[2])
_ = try FileManager.default.replaceItemAt(old, withItemAt: new, options: .usingNewMetadataOnly)
SWIFT
else
  mv "$stage/Rill.app" "$app"
fi
codesign --verify --strict --deep "$app"
echo "Installed and verified $app"
