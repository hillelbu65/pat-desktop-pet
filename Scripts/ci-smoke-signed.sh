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
IDENTITY="PAT CI Smoke"
PREV_KEYCHAIN="$(security default-keychain 2>/dev/null | tr -d '"' || true)"
APP_PID=""
NEG_PID=""

cleanup() {
  set +e
  if [[ -n "$APP_PID" ]]; then
    kill "$APP_PID" >/dev/null 2>&1
    wait "$APP_PID" >/dev/null 2>&1
  fi
  if [[ -n "$NEG_PID" ]]; then
    kill "$NEG_PID" >/dev/null 2>&1
    wait "$NEG_PID" >/dev/null 2>&1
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

make_cert() {
  local cn="$1"
  local stem="$2"
  cat > "$WORK/${stem}.cfg" <<EOF
[ req ]
distinguished_name = req_distinguished_name
x509_extensions = v3_codesign
prompt = no
[ req_distinguished_name ]
CN = ${cn}
[ v3_codesign ]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
EOF
  openssl req -x509 -newkey rsa:2048 \
    -keyout "$WORK/${stem}.key" \
    -out "$WORK/${stem}.crt" \
    -days 2 \
    -nodes \
    -config "$WORK/${stem}.cfg" \
    -extensions v3_codesign >/dev/null 2>&1
  openssl pkcs12 -export \
    -inkey "$WORK/${stem}.key" \
    -in "$WORK/${stem}.crt" \
    -out "$WORK/${stem}.p12" \
    -name "$cn" \
    -passout "pass:${PASSWORD}" >/dev/null
  security import "$WORK/${stem}.p12" \
    -k "$KEYCHAIN" \
    -P "$PASSWORD" \
    -A \
    -f pkcs12 \
    -T /usr/bin/codesign \
    -T /usr/bin/security >/dev/null
}

security create-keychain -p "$PASSWORD" "$KEYCHAIN" >/dev/null
security set-keychain-settings -lut 3600 "$KEYCHAIN" >/dev/null
security unlock-keychain -p "$PASSWORD" "$KEYCHAIN" >/dev/null
make_cert "$IDENTITY" "ci-smoke"
OTHER="PAT CI Other"
make_cert "$OTHER" "ci-other"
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

# Re-signing Sparkle with PAT's own certificate satisfies library validation by
# itself, so stripping the entitlement from that bundle still loads Sparkle.
# The control that isolates the entitlement signs Sparkle with a second
# throwaway certificate, then launches once without the entitlement and once with it.
resign_sparkle_as_other() {
  local app="$1"
  local fw="$app/Contents/Frameworks/Sparkle.framework/Versions/B"
  local target ident preserve
  sign_other() {
    target="$1"
    ident="$(codesign -dv "$target" 2>&1 | awk -F= '/^Identifier=/ {print $2; exit}')"
    preserve=()
    if [[ "$target" == *Downloader.xpc ]]; then
      preserve+=(--preserve-metadata=entitlements)
    fi
    codesign --force --options runtime --timestamp=none \
      --sign "$OTHER" \
      --keychain "$KEYCHAIN" \
      ${preserve[@]+"${preserve[@]}"} \
      "$target"
  }
  if [[ -d "$fw/XPCServices" ]]; then
    local xpc bin
    for xpc in "$fw/XPCServices/"*.xpc; do
      [[ -d "$xpc" ]] || continue
      if [[ -d "$xpc/Contents/MacOS" ]]; then
        for bin in "$xpc/Contents/MacOS/"*; do
          [[ -f "$bin" ]] && sign_other "$bin"
        done
      fi
      sign_other "$xpc"
    done
  fi
  [[ -f "$fw/Autoupdate" ]] && sign_other "$fw/Autoupdate"
  if [[ -d "$fw/Updater.app" ]]; then
    [[ -f "$fw/Updater.app/Contents/MacOS/Updater" ]] && sign_other "$fw/Updater.app/Contents/MacOS/Updater"
    sign_other "$fw/Updater.app"
  fi
  sign_other "$app/Contents/Frameworks/Sparkle.framework"
}

sign_app() {
  local app="$1"
  local entitlements="${2:-}"
  local args=(--force --options runtime --timestamp=none --sign "$IDENTITY" --keychain "$KEYCHAIN")
  if [[ -n "$entitlements" ]]; then
    args+=(--entitlements "$entitlements")
  fi
  codesign "${args[@]}" \
    --identifier "com.hilleldror.pat" \
    -r="designated => identifier \"com.hilleldror.pat\" and certificate leaf = H\"$LEAF\"" \
    "$app"
}

# Returns 0 when the process is alive and lsof shows this app's Sparkle.
sparkle_mapped() {
  local app="$1"
  local pid="$2"
  local sparkle
  sparkle="$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$app/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle")"
  kill -0 "$pid" 2>/dev/null || return 1
  lsof -p "$pid" -Fn | grep -qxF "n${sparkle}"
}

NEG="$WORK/PAT-other-sparkle.app"
cp -R "$ROOT/dist/PAT.app" "$NEG"
resign_sparkle_as_other "$NEG"
sign_app "$NEG"
if codesign -d --entitlements :- "$NEG" 2>/dev/null | grep -q disable-library-validation; then
  echo "The negative build still has disable-library-validation." >&2
  exit 1
fi
"$NEG/Contents/MacOS/PAT" >/tmp/pat-negative-smoke.log 2>&1 &
NEG_PID=$!
sleep 5
if sparkle_mapped "$NEG" "$NEG_PID"; then
  echo "PAT launched and loaded Sparkle without disable-library-validation." >&2
  cat /tmp/pat-negative-smoke.log >&2 || true
  exit 1
fi
kill "$NEG_PID" >/dev/null 2>&1 || true
wait "$NEG_PID" >/dev/null 2>&1 || true
NEG_PID=""
echo "Without the library-validation exception, a differently signed Sparkle did not stay loaded."

sign_app "$NEG" "$ROOT/Support/PAT.entitlements"
"$NEG/Contents/MacOS/PAT" >/tmp/pat-exception-smoke.log 2>&1 &
NEG_PID=$!
sleep 5
if ! sparkle_mapped "$NEG" "$NEG_PID"; then
  echo "The library-validation exception did not allow the differently signed Sparkle to load." >&2
  cat /tmp/pat-exception-smoke.log >&2 || true
  exit 1
fi
kill "$NEG_PID" >/dev/null 2>&1 || true
wait "$NEG_PID" >/dev/null 2>&1 || true
NEG_PID=""
echo "With the library-validation exception, the differently signed Sparkle loaded."
