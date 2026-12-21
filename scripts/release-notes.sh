#!/usr/bin/env bash
# Prints the GitHub release notes for a version: its section of CHANGELOG.md, then install steps.
#   scripts/release-notes.sh 0.1.7 > notes.md && gh release create v0.1.7 build/Gauge.zip --notes-file notes.md
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:?usage: scripts/release-notes.sh <version>}"

NOTES="$(awk -v v="$VERSION" '
    /^## / { if (found) exit; found = index($0, "## [" v "]") == 1; next }
    found
' CHANGELOG.md | sed -e 's/^### /## /')"

if [ -z "$(printf '%s' "$NOTES" | tr -d '[:space:]')" ]; then
    echo "No \"## [$VERSION]\" section in CHANGELOG.md. Rename [Unreleased] to [$VERSION] - $(date +%F) first." >&2
    exit 1
fi

printf '%s\n\n' "$(printf '%s' "$NOTES" | sed -e '/./,$!d')"
echo "Download **Gauge.zip** (universal: Apple Silicon and Intel), unzip, and move Gauge to Applications. Requires macOS 14 Sonoma or later. The app isn't notarized, so on first launch right-click it and choose **Open**."
