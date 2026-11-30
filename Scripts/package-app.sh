#!/usr/bin/env bash
# Builds dist/PAT.app and signs it with a stable certificate.
# macOS keeps Accessibility and Screen Recording permission for that certificate,
# so the same identity has to be used for every build.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

identities() {
  security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(.*\)"/\1/p'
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

  2. A self-signed certificate named "PAT Development".
     Keychain Access → Certificate Assistant → Create a Certificate…
     Identity Type: Self-Signed Root. Certificate Type: Code Signing.

The bundle id stays com.hilleldror.pat. Keep the same certificate so
Accessibility and Screen Recording permission survive the next build.
This script will not invent a one-off signature.
EOF
  exit 1
fi

swift build -c release --product PAT
APP="$ROOT/dist/PAT.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$ROOT/.build/release/PAT" "$APP/Contents/MacOS/PAT"
cp "$ROOT/Support/Info.plist" "$APP/Contents/Info.plist"
codesign --force --sign "$IDENTITY" --identifier "com.hilleldror.pat" "$APP"
codesign --verify --strict --verbose=2 "$APP"
echo "Signed dist/PAT.app with: $IDENTITY"
echo "Open it with: open \"$APP\""
