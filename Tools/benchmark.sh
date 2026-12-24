#!/bin/bash
# Pass a prepared directory with Source.mp4 (36 s), Source.mkv and Large.jpg for A/B runs.
set -euo pipefail
cd "$(dirname "$0")/.."
stage=$(mktemp -d)
trap '/bin/rm -r "$stage"' EXIT
dir="${1:-$stage}"
export PATH="/opt/homebrew/bin:$PATH"
if [[ -z "${1:-}" ]]; then
  ffmpeg -v error -nostdin -f lavfi -i testsrc2=size=1280x720:rate=24 -t 36 \
    -c:v libx264 -preset veryfast -pix_fmt yuv420p "$dir/Source.mp4"
  ffmpeg -v error -nostdin -i "$dir/Source.mp4" -c copy "$dir/Source.mkv"
  ffmpeg -v error -nostdin -f lavfi -i testsrc2=size=7200x4800 -q:v 3 -frames:v 1 "$dir/Large.jpg"
fi
sources=()
for source in Sources/Rill/*.swift; do
  [[ "$source" == Sources/Rill/Rill.swift ]] || sources+=("$source")
done
swiftc -O -whole-module-optimization -swift-version 5 -parse-as-library "${sources[@]}" Tools/Benchmark.swift -o "$stage/benchmark"
"$stage/benchmark" "$dir"
