#!/bin/bash
# Print one version's section of CHANGELOG.md, for the GitHub release notes.
#   ./Scripts/release/notes.sh [version]     (default: VERSION file)
set -euo pipefail
cd "$(dirname "$0")/../.."
version="${1:-$(sed -n 1p VERSION)}"
notes="$(awk -v head="## $version" '
  /^## / { found = ($0 == head || index($0, head " ") == 1); next }
  found  { print }' CHANGELOG.md)"
if [[ -z "${notes//[[:space:]]/}" ]]; then
  echo "✗ CHANGELOG.md has no section for $version." >&2
  exit 1
fi
printf '%s\n' "$notes"
