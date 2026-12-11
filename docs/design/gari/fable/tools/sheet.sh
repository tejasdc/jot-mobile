#!/usr/bin/env bash
# Contact sheet of a clip for checking it without playing it: sheet.sh <clip.mp4> <out.jpg> <t1> <t2> ...
set -euo pipefail
clip="$1"; out="$2"; shift 2; d=$(mktemp -d); i=0
for t in "$@"; do i=$((i+1)); ffmpeg -y -loglevel error -ss "$t" -i "$clip" -frames:v 1 "$d/$(printf %02d $i).png"; done
montage "$d"/*.png -tile "${COLS:-3}x" -geometry "${SIZE:-420}x+3+3" -background '#888' "$out"; rm -r "$d"
