#!/usr/bin/env bash
# Group conventional commit subjects into release note sections.
set -euo pipefail

input="${1:?usage: group.sh <file>}"
added="^feat(\([^)]*\))?!?:"
fixed="^fix(\([^)]*\))?!?:"

section() {
  local heading="$1" body="$2"
  [ -n "$body" ] || return 0
  printf '### %s\n%s\n\n' "$heading" "$body"
}

strip() {
  sed -E 's/^[a-z]+(\([^)]*\))?!?: *//; s/^/- /'
}

section Added   "$(grep -E  "$added" "$input" | strip || true)"
section Fixed   "$(grep -E  "$fixed" "$input" | strip || true)"
section Changed "$(grep -Ev "$added|$fixed" "$input" | strip || true)"
