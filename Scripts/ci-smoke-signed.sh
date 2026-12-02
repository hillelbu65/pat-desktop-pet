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
echo "SMOKE_MACOS_VERSION=$(sw_vers -productVersion) build $(sw_vers -buildVersion)"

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
  local ou="$3"
  cat > "$WORK/${stem}.cfg" <<EOF
[ req ]
distinguished_name = req_distinguished_name
x509_extensions = v3_codesign
prompt = no
[ req_distinguished_name ]
CN = ${cn}
OU = ${ou}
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
make_cert "$IDENTITY" "ci-smoke" "PATSMOKE01"
OTHER="PAT CI Other"
make_cert "$OTHER" "ci-other" "PATSMOKE02"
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
codesign --verify --strict --deep --verbose=2 "$ROOT/dist/PAT.app"

# macOS 27.2 rejects a hardened-runtime app whose TeamIdentifier is "not set"
# when it loads Sparkle, even if both are signed by the same certificate.
# The message is "different Team IDs". This runner is macOS 26 and still
# maps Sparkle in that case, so a launch that stays up is not the check.
team_of_app="$(codesign -dv "$ROOT/dist/PAT.app" 2>&1 | awk -F= '/^TeamIdentifier=/ {print $2; exit}')"
app_ents="$(codesign -d --entitlements - "$ROOT/dist/PAT.app" 2>&1 || true)"
echo "PAT TeamIdentifier=${team_of_app:-missing}"
if [[ "$team_of_app" == "not set" || -z "$team_of_app" ]]; then
  if ! printf '%s\n' "$app_ents" | grep -q 'com.apple.security.cs.disable-library-validation'; then
    echo "No Team ID and no library-validation exception. macOS 27 will not load Sparkle." >&2
    exit 1
  fi
fi
if printf '%s\n' "$app_ents" | grep 'com.apple.security.cs.' | grep -v 'disable-library-validation' | grep -q .; then
  echo "PAT has a runtime exception other than disable-library-validation." >&2
  printf '%s\n' "$app_ents" >&2
  exit 1
fi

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

# Same release signature as package-app.sh: one certificate and --options runtime.
# No library flag. Quarantine matches an app taken from a browser-downloaded DMG.
DMG_APP="$WORK/PAT-from-dmg.app"
cp -R "$ROOT/dist/PAT.app" "$DMG_APP"
flag_line="$(codesign -d --verbose=4 "$DMG_APP" 2>&1 | awk '/flags=/ { print; exit }')"
if ! printf '%s\n' "$flag_line" | grep -F '(runtime)' >/dev/null; then
  echo "The DMG copy is not signed with Hardened Runtime." >&2
  printf '%s\n' "$flag_line" >&2
  exit 1
fi
if printf '%s\n' "$flag_line" | grep -F 'library' >/dev/null; then
  echo "The DMG copy must keep the release flags. Do not add the library flag." >&2
  printf '%s\n' "$flag_line" >&2
  exit 1
fi
xattr -w com.apple.quarantine "0083;$(printf '%x' "$(date +%s)");Safari;$(uuidgen | tr '[:lower:]' '[:upper:]')" "$DMG_APP"
dmg_sparkle="$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$DMG_APP/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle")"
dmg_want="n${dmg_sparkle}"
"$DMG_APP/Contents/MacOS/PAT" >/tmp/pat-dmg-quarantine.log 2>&1 &
APP_PID=$!
sleep 5
if ! kill -0 "$APP_PID" 2>/dev/null; then
  echo "Quarantined PAT exited before 5 seconds." >&2
  cat /tmp/pat-dmg-quarantine.log >&2 || true
  exit 1
fi
if ! lsof -p "$APP_PID" -Fn | grep -qxF "$dmg_want"; then
  echo "lsof did not show $dmg_want" >&2
  lsof -p "$APP_PID" -Fn | grep -i sparkle >&2 || true
  exit 1
fi
kill "$APP_PID" >/dev/null 2>&1 || true
wait "$APP_PID" >/dev/null 2>&1 || true
APP_PID=""
echo "Quarantined DMG copy stayed up and mapped Sparkle from the app bundle."

python3 - <<'PY'
import plistlib
data = plistlib.load(open("Support/PAT.entitlements", "rb"))
allowed = "com.apple.security.cs.disable-library-validation"
if list(data) != [allowed] or data[allowed] is not True:
    raise SystemExit("PAT.entitlements must contain only disable-library-validation=true")
PY

reject_runtime_exceptions() {
  local target="$1"
  local dump
  dump="$(codesign -d --entitlements - "$target" 2>&1 || true)"
  if printf '%s\n' "$dump" | grep -q 'com.apple.security.cs.'; then
    echo "Runtime exception entitlement on $target" >&2
    printf '%s\n' "$dump" >&2
    exit 1
  fi
}
FW_CHECK="$ROOT/dist/PAT.app/Contents/Frameworks/Sparkle.framework/Versions/B"
require_runtime() {
  local target="$1"
  local line
  line="$(codesign -d --verbose=4 "$target" 2>&1 | awk '/flags=/ { print; exit }')"
  if ! printf '%s\n' "$line" | grep -F '(runtime)' >/dev/null; then
    echo "Hardened Runtime is off on $target" >&2
    printf '%s\n' "$line" >&2
    exit 1
  fi
}
require_runtime "$ROOT/dist/PAT.app"
require_runtime "$ROOT/dist/PAT.app/Contents/Frameworks/Sparkle.framework"
if [[ -f "$FW_CHECK/Sparkle" ]]; then
  require_runtime "$FW_CHECK/Sparkle"
  reject_runtime_exceptions "$FW_CHECK/Sparkle"
fi
if [[ -f "$FW_CHECK/Autoupdate" ]]; then
  require_runtime "$FW_CHECK/Autoupdate"
  reject_runtime_exceptions "$FW_CHECK/Autoupdate"
fi
if [[ -d "$FW_CHECK/Updater.app" ]]; then
  require_runtime "$FW_CHECK/Updater.app"
  reject_runtime_exceptions "$FW_CHECK/Updater.app"
fi
if [[ -f "$FW_CHECK/Updater.app/Contents/MacOS/Updater" ]]; then
  require_runtime "$FW_CHECK/Updater.app/Contents/MacOS/Updater"
  reject_runtime_exceptions "$FW_CHECK/Updater.app/Contents/MacOS/Updater"
fi
if [[ -d "$FW_CHECK/XPCServices/Downloader.xpc" ]]; then
  require_runtime "$FW_CHECK/XPCServices/Downloader.xpc"
  reject_runtime_exceptions "$FW_CHECK/XPCServices/Downloader.xpc"
fi
if [[ -f "$FW_CHECK/XPCServices/Downloader.xpc/Contents/MacOS/Downloader" ]]; then
  require_runtime "$FW_CHECK/XPCServices/Downloader.xpc/Contents/MacOS/Downloader"
  reject_runtime_exceptions "$FW_CHECK/XPCServices/Downloader.xpc/Contents/MacOS/Downloader"
fi
if [[ -d "$FW_CHECK/XPCServices/Installer.xpc" ]]; then
  require_runtime "$FW_CHECK/XPCServices/Installer.xpc"
  reject_runtime_exceptions "$FW_CHECK/XPCServices/Installer.xpc"
fi
if [[ -f "$FW_CHECK/XPCServices/Installer.xpc/Contents/MacOS/Installer" ]]; then
  require_runtime "$FW_CHECK/XPCServices/Installer.xpc/Contents/MacOS/Installer"
  reject_runtime_exceptions "$FW_CHECK/XPCServices/Installer.xpc/Contents/MacOS/Installer"
fi

# Not the release build. The release build uses only --options runtime, and
# install.sh fetches the zip with curl, which does not quarantine it.
# This check proves only: with quarantine and the library flag (--options runtime,library), dyld rejects a different signature.
resign_sparkle_as_other() {
  local app="$1"
  local fw="$app/Contents/Frameworks/Sparkle.framework/Versions/B"
  sign_other() {
    target="$1"
    codesign --force --options runtime --timestamp=none \
      --sign "$OTHER" \
      --keychain "$KEYCHAIN" \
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
  if [[ -f "$fw/Sparkle" ]]; then
    sign_other "$fw/Sparkle"
  fi
  if [[ -f "$fw/Autoupdate" ]]; then
    sign_other "$fw/Autoupdate"
  fi
  if [[ -d "$fw/Updater.app" ]]; then
    [[ -f "$fw/Updater.app/Contents/MacOS/Updater" ]] && sign_other "$fw/Updater.app/Contents/MacOS/Updater"
    sign_other "$fw/Updater.app"
  fi
  sign_other "$app/Contents/Frameworks/Sparkle.framework"
}

sign_app() {
  local app="$1"
  local options="${2:-runtime}"
  codesign --force --options "$options" --timestamp=none \
    --sign "$IDENTITY" \
    --keychain "$KEYCHAIN" \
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

team_of() {
  codesign -dv "$1" 2>&1 | awk -F= '/^TeamIdentifier=/ {print $2; exit}'
}

# with quarantine and the library flag (--options runtime,library), dyld rejects a different signature.
QUARANTINE_LIBRARY="$WORK/PAT-quarantine-library.app"
cp -R "$ROOT/dist/PAT.app" "$QUARANTINE_LIBRARY"
resign_sparkle_as_other "$QUARANTINE_LIBRARY"
sign_app "$QUARANTINE_LIBRARY" "runtime,library"
sparkle_bin="$QUARANTINE_LIBRARY/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle"
pat_team="$(team_of "$QUARANTINE_LIBRARY/Contents/MacOS/PAT")"
sparkle_team="$(team_of "$sparkle_bin")"
echo "Quarantine library-flag Team IDs: PAT=${pat_team:-missing} Sparkle=${sparkle_team:-missing}"
if ! codesign -dvv "$sparkle_bin" 2>&1 | grep -F "PAT CI Other" >/dev/null; then
  echo "Sparkle was not signed by the second certificate." >&2
  codesign -dvv "$sparkle_bin" >&2 || true
  exit 1
fi
quarantine="0083;$(date +%s);CI;00000000-0000-0000-0000-000000000000"
xattr -w com.apple.quarantine "$quarantine" "$QUARANTINE_LIBRARY"
xattr -w com.apple.quarantine "$quarantine" "$QUARANTINE_LIBRARY/Contents/MacOS/PAT"
xattr -w com.apple.quarantine "$quarantine" "$sparkle_bin"
QUARANTINE_LOG="/tmp/pat-quarantine-library.log"
: >"$QUARANTINE_LOG"
"$QUARANTINE_LIBRARY/Contents/MacOS/PAT" >"$QUARANTINE_LOG" 2>&1 &
NEG_PID=$!
sleep 5
if sparkle_mapped "$QUARANTINE_LIBRARY" "$NEG_PID"; then
  echo "Sparkle stayed loaded. This does not match: with quarantine and the library flag (--options runtime,library), dyld rejects a different signature." >&2
  cat "$QUARANTINE_LOG" >&2 || true
  exit 1
fi
kill "$NEG_PID" >/dev/null 2>&1 || true
wait "$NEG_PID" >/dev/null 2>&1 || true
NEG_PID=""
sparkle_in_bundle="Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle"
matched=""
while IFS= read -r line; do
  if printf '%s\n' "$line" | grep -F "$sparkle_in_bundle" >/dev/null \
    && printf '%s\n' "$line" | grep -Ei 'code signature|code-signature|Team ID|team identifier|not valid for use in process' >/dev/null; then
    matched="$line"
    break
  fi
done <"$QUARANTINE_LOG"
if [[ -z "$matched" ]]; then
  echo "No single log line named $sparkle_in_bundle together with the rejection reason." >&2
  cat "$QUARANTINE_LOG" >&2 || true
  exit 1
fi
echo "with quarantine and the library flag (--options runtime,library), dyld rejects a different signature."
echo "$matched"
