#!/usr/bin/env bash
# Regenerate the downloadable profile PDFs from the HTML sources.
# Usage: scripts/export_profile_pdfs.sh   (from anywhere)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BROWSER="${BROWSER:-}"
if [ -z "$BROWSER" ]; then
  for c in chromium chromium-browser google-chrome google-chrome-stable; do
    if command -v "$c" >/dev/null 2>&1; then BROWSER="$c"; break; fi
  done
fi
[ -n "$BROWSER" ] || { echo "No Chromium-family browser found" >&2; exit 1; }
for name in profile profile-gcc profile-academics; do
  "$BROWSER" --headless --disable-gpu --no-sandbox --no-pdf-header-footer \
    --print-to-pdf="$ROOT/$name.pdf" "file://$ROOT/$name.html" >/dev/null 2>&1
  [ -s "$ROOT/$name.pdf" ] || { echo "Failed: $name" >&2; exit 1; }
  echo "wrote $name.pdf ($(wc -c < "$ROOT/$name.pdf") bytes)"
done
