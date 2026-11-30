#!/usr/bin/env bash
# Launches an unsigned PAT.app and checks the dyld load line for the
# Sparkle binary inside that bundle. A log line that merely mentions
# Sparkle.framework is not enough.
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

exact="$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle")"
# Unsigned only, so dyld will print library loads. The signed smoke test does not set these.
DYLD_PRINT_LIBRARIES=1 DYLD_PRINT_LIBRARIES_POST_LAUNCH=1 \
  "$APP/Contents/MacOS/PAT" >/tmp/pat-smoke.log 2>&1 &
pid=$!
sleep 5
if ! kill -0 "$pid" 2>/dev/null; then
  echo "PAT exited before 5 seconds." >&2
  cat /tmp/pat-smoke.log >&2 || true
  exit 1
fi
if ! grep -F "$exact" /tmp/pat-smoke.log | grep -i dyld >/dev/null; then
  echo "dyld did not record a load of $exact." >&2
  cat /tmp/pat-smoke.log >&2 || true
  kill "$pid" >/dev/null 2>&1 || true
  exit 1
fi
kill "$pid" >/dev/null 2>&1 || true
wait "$pid" >/dev/null 2>&1 || true
echo "Unsigned PAT stayed up and dyld loaded Sparkle from the bundle."
