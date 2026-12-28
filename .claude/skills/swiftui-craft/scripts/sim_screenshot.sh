#!/usr/bin/env bash
# Capture a screenshot of the booted iOS/watchOS simulator for design review.
# Usage: scripts/sim_screenshot.sh [name] [--dark|--light]
# Output: .design-review/<name>-<timestamp>.png
set -euo pipefail

NAME="${1:-screen}"
APPEARANCE="${2:-}"
OUT="${DESIGN_REVIEW_DIR:-.design-review}"
mkdir -p "$OUT"

if ! xcrun simctl list devices booted | grep -q Booted; then
  echo "No booted simulator. Run your app in a simulator first." >&2
  exit 1
fi

case "$APPEARANCE" in
  --dark)  xcrun simctl ui booted appearance dark;  sleep 1 ;;
  --light) xcrun simctl ui booted appearance light; sleep 1 ;;
esac

FILE="$OUT/${NAME}-$(date +%Y%m%d-%H%M%S).png"
xcrun simctl io booted screenshot "$FILE"
echo "$FILE"
