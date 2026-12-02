#!/usr/bin/env bash
# Builds dist/PAT.app and signs it with a stable certificate.
# macOS keeps Accessibility and Screen Recording permission for that certificate,
# so the same identity has to be used for every build.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

identities() {
  if [[ -n "${PAT_KEYCHAIN_PATH:-}" ]]; then
    security find-identity -p codesigning "$PAT_KEYCHAIN_PATH" 2>/dev/null | sed -n 's/.*"\([^"]*\)".*/\1/p'
  else
    security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\([^"]*\)".*/\1/p'
  fi
}

if [[ -n "${PAT_SIGN_IDENTITY:-}" ]]; then
  IDENTITY="$PAT_SIGN_IDENTITY"
else
  IDENTITY="$(identities | grep -F "Apple Development" | head -n 1 || true)"
  if [[ -z "$IDENTITY" ]]; then
    IDENTITY="$(identities | grep -Fx "PAT Development" | head -n 1 || true)"
  fi
fi

if [[ -z "${IDENTITY:-}" ]] || ! identities | grep -Fx "$IDENTITY" >/dev/null; then
  cat <<EOF >&2
PAT needs a stable code signing certificate before it can be packaged.

Use one of these, then run this script again:

  1. Xcode's free Personal Team. Open Xcode, sign in with an Apple ID,
     and let it create an Apple Development certificate. Then:
       PAT_SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" $0

  2. A self-signed certificate named "PAT Development":
       ./Scripts/make-signing-cert.sh --import-keychain

The bundle id stays com.hilleldror.pat. Keep the same certificate so
Accessibility and Screen Recording permission survive the next build.
This script will not invent a one-off signature.
EOF
  exit 1
fi

if [[ -n "${PAT_BINARY:-}" ]]; then
  BIN="$PAT_BINARY"
  if [[ ! -f "$BIN" ]]; then
    echo "PAT_BINARY does not exist: $BIN" >&2
    exit 1
  fi
else
  swift build -c release --product PAT
  BIN="$(swift build -c release --product PAT --show-bin-path)/PAT"
fi

APP="$ROOT/dist/PAT.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/PAT"
chmod +x "$APP/Contents/MacOS/PAT"
cp "$ROOT/Support/Info.plist" "$APP/Contents/Info.plist"
# SUPublicEDKey is committed in Support/Info.plist. Do not replace it from a secret.

FRAMEWORK="$(find "$ROOT/.build" -type d -path "*macos-arm64_x86_64/Sparkle.framework" | head -n 1 || true)"
if [[ -z "$FRAMEWORK" || ! -d "$FRAMEWORK/Versions/B" ]]; then
  echo "Sparkle.framework was not in the build. PAT cannot launch without it." >&2
  exit 1
fi
mkdir -p "$APP/Contents/Frameworks"
ditto "$FRAMEWORK" "$APP/Contents/Frameworks/Sparkle.framework"
if ! otool -l "$APP/Contents/MacOS/PAT" | grep -A2 LC_RPATH | grep -q "@executable_path/../Frameworks"; then
  install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/PAT"
fi
if ! otool -L "$APP/Contents/MacOS/PAT" | grep -q "@rpath/Sparkle.framework"; then
  echo "PAT is not linked to Sparkle with @rpath." >&2
  otool -L "$APP/Contents/MacOS/PAT" >&2
  exit 1
fi

# A self-signed certificate has no Apple timestamp and no Team ID.
# Hardened Runtime stays on. macOS 27 treats a missing Team ID as a mismatch
# and will not load Sparkle, even when the certificate is the same.
# The only exception is library validation, on the app itself.
# Sign inside out. Do not use --deep.
# -Z prints the hash. The keychain, when there is one, is a positional argument.
if [[ -n "${PAT_KEYCHAIN_PATH:-}" ]]; then
  LEAF="$(security find-certificate -c "$IDENTITY" -Z "$PAT_KEYCHAIN_PATH" | awk -F': ' '/SHA-1 hash/ {print $2; exit}' | tr -d ':' | tr '[:lower:]' '[:upper:]')"
else
  LEAF="$(security find-certificate -c "$IDENTITY" -Z | awk -F': ' '/SHA-1 hash/ {print $2; exit}' | tr -d ':' | tr '[:lower:]' '[:upper:]')"
fi
if [[ -z "$LEAF" ]]; then
  echo "Could not read the SHA-1 of $IDENTITY." >&2
  exit 1
fi
sign_args=(--force --options runtime --timestamp=none --sign "$IDENTITY")
if [[ -n "${PAT_KEYCHAIN_PATH:-}" ]]; then
  sign_args+=(--keychain "$PAT_KEYCHAIN_PATH")
fi
identifier_of() {
  codesign -dv "$1" 2>&1 | awk -F= '/^Identifier=/ {print $2; exit}'
}
# Drop com.apple.security.cs.* and keep any other entitlement Sparkle shipped with.
# Prints a plist path when something remains, and nothing when the target should be signed bare.
filtered_entitlements() {
  local target="$1"
  local raw filtered
  raw="$(mktemp)"
  filtered="$(mktemp)"
  codesign -d --entitlements :- "$target" >"$raw" 2>/dev/null || true
  if python3 - "$raw" "$filtered" <<'PY'
import plistlib, sys
raw = open(sys.argv[1], "rb").read()
start = raw.find(b"<?xml")
if start < 0:
    start = raw.find(b"<plist")
if start < 0:
    sys.exit(1)
try:
    data = plistlib.loads(raw[start:])
except Exception:
    sys.exit(1)
if not isinstance(data, dict):
    sys.exit(1)
cleaned = {k: v for k, v in data.items() if not str(k).startswith("com.apple.security.cs.")}
if not cleaned:
    sys.exit(1)
with open(sys.argv[2], "wb") as handle:
    plistlib.dump(cleaned, handle)
PY
  then
    rm -f "$raw"
    printf '%s\n' "$filtered"
  else
    rm -f "$raw" "$filtered"
  fi
}
sign_nested() {
  local target="$1"
  local ident extra=() entitlements
  ident="$(identifier_of "$target")"
  if [[ -z "$ident" ]]; then
    echo "No identifier on $target" >&2
    exit 1
  fi
  entitlements="$(filtered_entitlements "$target")"
  if [[ -n "$entitlements" ]]; then
    extra+=(--entitlements "$entitlements")
  fi
  # An empty extra array is an unbound expansion on macOS bash 3.2.
  # --identifier keeps the existing name. Without it, a bare binary such as
  # Autoupdate is renamed to its filename and no longer matches the requirement.
  codesign "${sign_args[@]}" ${extra[@]+"${extra[@]}"} \
    --identifier "$ident" \
    -r="designated => identifier \"$ident\" and certificate leaf = H\"$LEAF\"" \
    "$target"
  if [[ -n "$entitlements" ]]; then
    rm -f "$entitlements"
  fi
}
FW="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
if [[ -d "$FW/XPCServices" ]]; then
  for xpc in "$FW/XPCServices/"*.xpc; do
    [[ -d "$xpc" ]] || continue
    if [[ -d "$xpc/Contents/MacOS" ]]; then
      for bin in "$xpc/Contents/MacOS/"*; do
        [[ -f "$bin" ]] && sign_nested "$bin"
      done
    fi
    sign_nested "$xpc"
  done
fi
if [[ -f "$FW/Autoupdate" ]]; then
  sign_nested "$FW/Autoupdate"
fi
if [[ -d "$FW/Updater.app" ]]; then
  if [[ -f "$FW/Updater.app/Contents/MacOS/Updater" ]]; then
    sign_nested "$FW/Updater.app/Contents/MacOS/Updater"
  fi
  sign_nested "$FW/Updater.app"
fi
sign_nested "$APP/Contents/Frameworks/Sparkle.framework"
codesign "${sign_args[@]}" \
  --identifier "com.hilleldror.pat" \
  --entitlements "$ROOT/Support/PAT.entitlements" \
  -r="designated => identifier \"com.hilleldror.pat\" and certificate leaf = H\"$LEAF\"" \
  "$APP"
codesign --verify --strict --deep --verbose=2 "$APP"
echo "PAT_LEAF_SHA1=$LEAF" >> "${GITHUB_ENV:-/dev/null}" || true
export PAT_LEAF_SHA1="$LEAF"
echo "Signed dist/PAT.app with: $IDENTITY"
if lipo -archs "$APP/Contents/MacOS/PAT" >/dev/null 2>&1; then
  echo "Architectures: $(lipo -archs "$APP/Contents/MacOS/PAT")"
fi
echo "Open it with: open \"$APP\""
