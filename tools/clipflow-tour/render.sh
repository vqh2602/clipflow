#!/bin/bash
# Run on macOS with SF Pro Display, Menlo, Node.js and ffmpeg.
# Install the renderer once with npm install --prefix tools/clipflow-tour --no-save @napi-rs/canvas@1.2.1
set -euo pipefail
studio="$(cd "$(dirname "$0")" && pwd)"
out="$studio/../../website/media"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
cd "$scratch"
node "$studio/film.cjs"
node "$studio/film.cjs" render | ffmpeg -loglevel error -f rawvideo -pix_fmt rgba \
  -s 1920x1080 -r 60 -i - -c:v libx264 -preset veryfast -crf 17 -pix_fmt yuv420p \
  -g 120 -force_key_frames 'expr:gte(t,n_forced*7)' -movflags +faststart nine.mp4
cp test02.jpg "$out/nine.jpg"
cp nine.mp4 "$out/nine.mp4"
