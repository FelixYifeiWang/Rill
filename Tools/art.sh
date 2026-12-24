#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out=.build/Examples
mkdir -p "$out"
if [[ -s "$out/Daybreak.mp4" && -s "$out/Blue Hour.jpg" &&
      "$out/Daybreak.mp4" -nt Tools/Coast.c && "$out/Daybreak.mp4" -nt Tools/art.sh ]]; then
  exit 0
fi
echo "Rendering the bundled examples…"
export PATH="/opt/homebrew/bin:$PATH"
temp=$(mktemp -d .build/art.XXXXXXXX)
trap '/bin/rm -r "$temp"' EXIT
clang -O3 -ffast-math Tools/Coast.c -o "$temp/coast"
render() {
  ffmpeg -loglevel error -y -f rawvideo -pixel_format rgb24 -video_size "$1" -framerate 24 -i - "${@:2}"
}
"$temp/coast" blue | render 2400x1600 -frames:v 1 -q:v 2 "$temp/Blue Hour.jpg"
"$temp/coast" | render 1280x720 -pix_fmt yuv420p -preset fast -crf 18 -movflags +faststart "$temp/Daybreak.mp4"
mv "$temp/Blue Hour.jpg" "$temp/Daybreak.mp4" "$out/"
