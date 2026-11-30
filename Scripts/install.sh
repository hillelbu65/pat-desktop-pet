#!/usr/bin/env bash
# Installs or updates PAT from the latest GitHub Release.
# Read it first: https://github.com/hillelbu65/pat-desktop-pet/blob/main/Scripts/install.sh
#
# curl does not mark the zip as quarantined, so the first open is not
# stopped by Gatekeeper. This script does not change Gatekeeper.

set -euo pipefail

if [[ "$(uname)" != "Darwin" ]]; then
  echo "PAT installs on a Mac." >&2
  exit 1
fi

base="https://github.com/hillelbu65/pat-desktop-pet/releases/latest/download"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

curl -fsSL -o "$work/PAT.zip" "$base/PAT.zip"
curl -fsSL -o "$work/PAT.zip.sha256" "$base/PAT.zip.sha256"

if ! (cd "$work" && shasum -a 256 -c PAT.zip.sha256); then
  echo "PAT.zip does not match PAT.zip.sha256. Nothing was installed." >&2
  exit 1
fi

ditto -x -k "$work/PAT.zip" "$work"
if [[ ! -d "$work/PAT.app" ]]; then
  echo "PAT.zip did not contain PAT.app. Nothing was installed." >&2
  exit 1
fi

osascript -e 'tell application "PAT" to quit' >/dev/null 2>&1 || true
sleep 1
if pgrep -qx PAT >/dev/null 2>&1; then
  killall PAT >/dev/null 2>&1 || true
fi

if [[ -d /Applications/PAT.app && -w /Applications ]]; then
  dest="/Applications"
elif [[ -d "${HOME}/Applications/PAT.app" ]]; then
  dest="${HOME}/Applications"
elif [[ -w /Applications ]]; then
  dest="/Applications"
else
  dest="${HOME}/Applications"
  mkdir -p "$dest"
fi

rm -rf "${dest}/PAT.app"
ditto "$work/PAT.app" "${dest}/PAT.app"
echo "PAT is in ${dest}/PAT.app"
open "${dest}/PAT.app"
