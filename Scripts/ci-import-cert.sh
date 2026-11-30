#!/usr/bin/env bash
# Imports the PAT Development certificate from the protected "release"
# environment into a temporary keychain. The private key and passwords are
# never printed. If the secrets are missing, this exits before anything is signed.
set +x
set -euo pipefail

if [[ -z "${MACOS_CERT_P12_BASE64:-}" || -z "${MACOS_CERT_PASSWORD:-}" ]]; then
  cat <<'EOF' >&2
::error::The release environment needs MACOS_CERT_P12_BASE64 and MACOS_CERT_PASSWORD.
Store those two values as secrets on the release environment, which allows tags
matching v*. Scripts/make-signing-cert.sh prints them.
This workflow will not sign the app with a one-off signature.
EOF
  exit 1
fi

KEYCHAIN_PATH="${RUNNER_TEMP}/pat-signing.keychain-db"
P12_PATH="${RUNNER_TEMP}/pat-cert.p12"
KEYCHAIN_PASSWORD="$(openssl rand -base64 32 | tr -d '/+=\n')"
echo "::add-mask::${KEYCHAIN_PASSWORD}"

cleanup_files() {
  rm -f "$P12_PATH"
}
trap cleanup_files EXIT

echo "$MACOS_CERT_P12_BASE64" | base64 -D -o "$P12_PATH"

security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH"
security set-keychain-settings -lut 21600 "$KEYCHAIN_PATH"
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH"
security import "$P12_PATH" \
  -k "$KEYCHAIN_PATH" \
  -P "$MACOS_CERT_PASSWORD" \
  -A \
  -f pkcs12 \
  -T /usr/bin/codesign \
  -T /usr/bin/security >/dev/null
security set-key-partition-list \
  -S apple-tool:,apple:,codesign: \
  -s \
  -k "$KEYCHAIN_PASSWORD" \
  "$KEYCHAIN_PATH" >/dev/null
security list-keychains -d user -s "$KEYCHAIN_PATH" $(security list-keychains -d user | tr -d '"') >/dev/null
security default-keychain -s "$KEYCHAIN_PATH" >/dev/null

CERT_PATH="${RUNNER_TEMP}/pat-cert.pem"
if security find-certificate -c "PAT Development" -p "$KEYCHAIN_PATH" > "$CERT_PATH"; then
  security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN_PATH" "$CERT_PATH" >/dev/null 2>&1 || true
fi
rm -f "$CERT_PATH"

identity_names() {
  security find-identity -p codesigning "$KEYCHAIN_PATH" 2>/dev/null | sed -n 's/.*"\([^"]*\)".*/\1/p'
}

if ! identity_names | grep -Fx "PAT Development" >/dev/null; then
  echo "::error::The imported certificate is not a code signing identity named PAT Development." >&2
  echo "Code signing identity names found:" >&2
  identity_names >&2 || true
  exit 1
fi

if [[ -n "${GITHUB_ENV:-}" ]]; then
  echo "PAT_KEYCHAIN_PATH=$KEYCHAIN_PATH" >> "$GITHUB_ENV"
fi
echo "Imported the PAT Development certificate into a temporary keychain."
