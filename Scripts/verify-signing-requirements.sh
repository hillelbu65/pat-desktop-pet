#!/usr/bin/env bash
# Prints each designated requirement and fails unless it pins the PAT Development leaf.
set -euo pipefail

APP="${1:-dist/PAT.app}"
LEAF="${PAT_LEAF_SHA1:-}"
if [[ -z "$LEAF" ]]; then
  echo "PAT_LEAF_SHA1 is not set." >&2
  exit 1
fi

check() {
  local target="$1"
  echo "---- codesign -d -r- $target"
  local dump
  dump="$(codesign -d -r- "$target" 2>&1)"
  printf '%s\n' "$dump"
  if ! printf '%s\n' "$dump" | grep -iF "certificate leaf = H\"$LEAF\"" >/dev/null; then
    echo "Requirement for $target does not pin certificate leaf = H\"$LEAF\"." >&2
    exit 1
  fi
  if printf '%s\n' "$dump" | grep -E 'designated => signed$' >/dev/null; then
    echo "Requirement for $target is only 'signed'." >&2
    exit 1
  fi
}

check "$APP"
check "$APP/Contents/Frameworks/Sparkle.framework"
FW="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
if [[ -d "$FW/XPCServices" ]]; then
  for xpc in "$FW/XPCServices/"*.xpc; do
    [[ -e "$xpc" ]] || continue
    check "$xpc"
  done
fi
[[ -f "$FW/Autoupdate" ]] && check "$FW/Autoupdate"
[[ -d "$FW/Updater.app" ]] && check "$FW/Updater.app"
