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
if [[ -n "${SPARKLE_PUBLIC_ED_KEY:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Delete :SUPublicEDKey" "$APP/Contents/Info.plist" >/dev/null 2>&1 || true
  /usr/libexec/PlistBuddy -c "Add :SUPublicEDKey string ${SPARKLE_PUBLIC_ED_KEY}" "$APP/Contents/Info.plist"
fi
# A self-signed certificate has no Apple timestamp. Skipping the timestamp
# keeps the signature valid without a paid developer account.
sign_args=(--force --timestamp=none --sign "$IDENTITY" --identifier "com.hilleldror.pat")
if [[ -n "${PAT_KEYCHAIN_PATH:-}" ]]; then
  sign_args+=(--keychain "$PAT_KEYCHAIN_PATH")
fi
codesign "${sign_args[@]}" "$APP"
codesign --verify --strict --verbose=2 "$APP"
echo "Signed dist/PAT.app with: $IDENTITY"
if lipo -archs "$APP/Contents/MacOS/PAT" >/dev/null 2>&1; then
  echo "Architectures: $(lipo -archs "$APP/Contents/MacOS/PAT")"
fi
echo "Open it with: open \"$APP\""
