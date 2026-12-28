#!/usr/bin/env bash
# Fetch Apple Human Interface Guidelines pages as Markdown into a local cache.
# Usage: scripts/fetch_hig.sh materials motion app-icons
# Output: .hig-cache/<slug>.md  (do not commit: the content is Apple's)
set -euo pipefail

if [ "$#" -eq 0 ]; then
  echo "Usage: $0 <slug> [<slug>...]   e.g. $0 materials motion sf-symbols" >&2
  exit 1
fi

BASE="https://developer.apple.com/design/human-interface-guidelines"
OUT="${HIG_CACHE_DIR:-.hig-cache}"
mkdir -p "$OUT"

for slug in "$@"; do
  # Allow only simple slugs (letters, digits, hyphens) to avoid path tricks.
  if ! [[ "$slug" =~ ^[a-z0-9-]+$ ]]; then
    echo "skip: invalid slug '$slug'" >&2
    continue
  fi
  if curl -fsSL "$BASE/$slug.md" -o "$OUT/$slug.md"; then
    echo "ok:   $OUT/$slug.md"
  else
    echo "fail: $slug (check the slug in the HIG index: $BASE.md)" >&2
  fi
done
