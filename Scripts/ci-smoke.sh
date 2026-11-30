#!/usr/bin/env bash
# Launches an unsigned PAT.app long enough to see that Sparkle loaded.
# This build does not use Hardened Runtime. The signed release build does.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

BIN="${PAT_BINARY:-}"
if [[ -z "$BIN" ]]; then
  BIN="$(swift build -c release --product PAT --show-bin-path 2>/dev/null | tail -n 1)/PAT"
fi
FRAMEWORK="$(find "$ROOT/.build" -type d -path "*macos-arm64_x86_64/Sparkle.framework" | head -n 1)"
if [[ ! -x "$BIN" || -z "$FRAMEWORK" ]]; then
  echo "Need a built PAT and Sparkle.framework before the smoke test." >&2
  exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
APP="$WORK/PAT.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks"
cp "$BIN" "$APP/Contents/MacOS/PAT"
cp "$ROOT/Support/Info.plist" "$APP/Contents/Info.plist"
ditto "$FRAMEWORK" "$APP/Contents/Frameworks/Sparkle.framework"
if ! otool -l "$APP/Contents/MacOS/PAT" | grep -A2 LC_RPATH | grep -q "@executable_path/../Frameworks"; then
  install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/PAT"
fi

# Unsigned smoke build only. The signed app does not allow dyld environment variables.
DYLD_PRINT_LIBRARIES=1 DYLD_PRINT_LIBRARIES_POST_LAUNCH=1 \
  "$APP/Contents/MacOS/PAT" >/tmp/pat-smoke.log 2>&1 &
pid=$!
sleep 5
if ! kill -0 "$pid" 2>/dev/null; then
  echo "PAT exited before 5 seconds." >&2
  cat /tmp/pat-smoke.log >&2 || true
  exit 1
fi
loaded=0
if grep -q "Sparkle.framework" /tmp/pat-smoke.log; then
  loaded=1
fi
if lsof -p "$pid" 2>/dev/null | grep -q "Sparkle.framework"; then
  loaded=1
fi
if vmmap "$pid" 2>/dev/null | grep -q "Sparkle"; then
  loaded=1
fi
if [[ "$loaded" -ne 1 ]]; then
  echo "Sparkle was not loaded in PAT." >&2
  echo "---- linked ----" >&2
  otool -L "$APP/Contents/MacOS/PAT" >&2 || true
  echo "---- log ----" >&2
  cat /tmp/pat-smoke.log >&2 || true
  kill "$pid" >/dev/null 2>&1 || true
  exit 1
fi
kill "$pid" >/dev/null 2>&1 || true
wait "$pid" >/dev/null 2>&1 || true
echo "PAT stayed up and loaded Sparkle."
