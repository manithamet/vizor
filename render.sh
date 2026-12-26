#!/bin/zsh
# Draw Vizor's real screens to PNGs with made-up songs, without installing it.
#   ./render.sh               every screen
#   ./render.sh open          only the ones whose name starts with "open"
# The images land in .build/renders (or $VIZOR_RENDER_DIR).
set -euo pipefail
cd "$(dirname "$0")"

SCRATCH=".build/render"
OUT="${VIZOR_RENDER_DIR:-.build/renders}"
swift build --scratch-path "$SCRATCH" -Xswiftc -DVIZOR_RENDER
# Its own name gives it its own saved settings, apart from the real app's.
BIN="$(swift build --scratch-path "$SCRATCH" --show-bin-path)"
cp "$BIN/Vizor" "$BIN/vizor-render"
"$BIN/vizor-render" "$OUT" "${1:-}"
echo "Saved in $OUT"
