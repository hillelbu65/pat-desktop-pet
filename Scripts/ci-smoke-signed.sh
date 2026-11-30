#!/usr/bin/env bash
# Signs PAT with a throwaway self-signed certificate (no Team ID) and launches it.
# Uses Scripts/package-app.sh, the same path as a release. Does not read release secrets.
set +x
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [[ "$(uname)" != "Darwin" ]]; then
  echo "The signed smoke test runs on a Mac." >&2
  exit 1
fi

BIN="${PAT_BINARY:-}"
if [[ -z "$BIN" ]]; then
  BIN="$(swift build -c release --product PAT --show-bin-path 2>/dev/null | tail -n 1)/PAT"
fi
if [[ ! -x "$BIN" ]]; then
  echo "Need a built PAT before the signed smoke test." >&2
  exit 1
fi

WORK="$(mktemp -d)"
KEYCHAIN="$WORK/ci-smoke.keychain-db"
P12="$WORK/ci-smoke.p12"
IDENTITY="PAT CI Smoke"
PREV_KEYCHAIN="$(security default-keychain 2>/dev/null | tr -d '"' || true)"
APP_PID=""
NEG_PID=""

cleanup() {
  if [[ -n "$APP_PID" ]]; then
    kill "$APP_PID" >/dev/null 2>&1 || true
  fi
  if [[ -n "$NEG_PID" ]]; then
    kill "$NEG_PID" >/dev/null 2>&1 || true
  fi
  if [[ -f "$KEYCHAIN" ]]; then
    security delete-keychain "$KEYCHAIN" >/dev/null 2>&1 || true
  fi
  if [[ -n "$PREV_KEYCHAIN" && -f "$PREV_KEYCHAIN" ]]; then
    security default-keychain -s "$PREV_KEYCHAIN" >/dev/null 2>&1 || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

PASSWORD="$(openssl rand -base64 32 | tr -d '/+=\n' | cut -c1-24)"
if [[ -n "${GITHUB_ACTIONS:-}" ]]; then
  echo "::add-mask::$PASSWORD"
fi

cat > "$WORK/cert.cfg" <<'EOF'
[ req ]
distinguished_name = req_distinguished_name
x509_extensions = v3_codesign
prompt = no
[ req_distinguished_name ]
CN = PAT CI Smoke
[ v3_codesign ]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
EOF

openssl req -x509 -newkey rsa:2048 \
  -keyout "$WORK/ci-smoke.key" \
  -out "$WORK/ci-smoke.crt" \
  -days 2 \
  -nodes \
  -config "$WORK/cert.cfg" \
  -extensions v3_codesign >/dev/null 2>&1
openssl pkcs12 -export \
  -inkey "$WORK/ci-smoke.key" \
  -in "$WORK/ci-smoke.crt" \
  -out "$P12" \
  -name "$IDENTITY" \
  -passout "pass:${PASSWORD}" >/dev/null

security create-keychain -p "$PASSWORD" "$KEYCHAIN" >/dev/null
security set-keychain-settings -lut 3600 "$KEYCHAIN" >/dev/null
security unlock-keychain -p "$PASSWORD" "$KEYCHAIN" >/dev/null
security import "$P12" \
  -k "$KEYCHAIN" \
  -P "$PASSWORD" \
  -A \
  -f pkcs12 \
  -T /usr/bin/codesign \
  -T /usr/bin/security >/dev/null
security set-key-partition-list \
  -S apple-tool:,apple:,codesign: \
  -s \
  -k "$PASSWORD" \
  "$KEYCHAIN" >/dev/null
security list-keychains -d user -s "$KEYCHAIN" $(security list-keychains -d user | tr -d '"') >/dev/null
security default-keychain -s "$KEYCHAIN" >/dev/null

export PAT_BINARY="$BIN"
export PAT_KEYCHAIN_PATH="$KEYCHAIN"
export PAT_SIGN_IDENTITY="$IDENTITY"
./Scripts/package-app.sh

LEAF="$(security find-certificate -c "$IDENTITY" -Z "$KEYCHAIN" | awk -F': ' '/SHA-1 hash/ {print $2; exit}' | tr -d ':' | tr '[:lower:]' '[:upper:]')"
export PAT_LEAF_SHA1="$LEAF"
./Scripts/verify-signing-requirements.sh "$ROOT/dist/PAT.app"

sparkle="$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$ROOT/dist/PAT.app/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle")"
want="n${sparkle}"

"$ROOT/dist/PAT.app/Contents/MacOS/PAT" >/tmp/pat-signed-smoke.log 2>&1 &
APP_PID=$!
sleep 5
if ! kill -0 "$APP_PID" 2>/dev/null; then
  echo "Signed PAT exited before 5 seconds." >&2
  cat /tmp/pat-signed-smoke.log >&2 || true
  exit 1
fi
if ! lsof -p "$APP_PID" -Fn | grep -qxF "$want"; then
  echo "lsof did not show $want" >&2
  lsof -p "$APP_PID" -Fn | grep -i sparkle >&2 || true
  exit 1
fi
kill "$APP_PID" >/dev/null 2>&1 || true
wait "$APP_PID" >/dev/null 2>&1 || true
APP_PID=""
echo "Signed PAT stayed up and mapped Sparkle from the app bundle."

# Negative control: same signature, without the library-validation exception.
NEG="$WORK/PAT-no-exception.app"
cp -R "$ROOT/dist/PAT.app" "$NEG"
codesign --force --options runtime --timestamp=none \
  --sign "$IDENTITY" \
  --keychain "$KEYCHAIN" \
  --identifier "com.hilleldror.pat" \
  -r="designated => identifier \"com.hilleldror.pat\" and certificate leaf = H\"$LEAF\"" \
  "$NEG"
if codesign -d --entitlements :- "$NEG" 2>/dev/null | grep -q disable-library-validation; then
  echo "The negative build still has disable-library-validation." >&2
  exit 1
fi
"$NEG/Contents/MacOS/PAT" >/tmp/pat-negative-smoke.log 2>&1 &
NEG_PID=$!
sleep 5
negative_ok=0
if ! kill -0 "$NEG_PID" 2>/dev/null; then
  negative_ok=1
else
  neg_sparkle="$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$NEG/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle")"
  if ! lsof -p "$NEG_PID" -Fn | grep -qxF "n${neg_sparkle}"; then
    negative_ok=1
  fi
fi
if [[ "$negative_ok" -ne 1 ]]; then
  echo "PAT launched and loaded Sparkle without disable-library-validation." >&2
  exit 1
fi
if [[ -n "$NEG_PID" ]]; then
  kill "$NEG_PID" >/dev/null 2>&1 || true
  wait "$NEG_PID" >/dev/null 2>&1 || true
  NEG_PID=""
fi
echo "Without the library-validation exception, PAT did not keep Sparkle loaded."
