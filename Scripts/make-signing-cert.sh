#!/usr/bin/env bash
# Creates a self-signed code signing certificate named "PAT Development".
# Prints the two GitHub Actions secrets that Releases needs, then deletes the
# key files. Nothing is written into the repository.
#
#   ./Scripts/make-signing-cert.sh
#   ./Scripts/make-signing-cert.sh --import-keychain
#
# --import-keychain also puts the certificate in the login keychain so
# Scripts/package-app.sh can sign a local build. That flag only works on a Mac.
set -euo pipefail

IMPORT_KEYCHAIN=0
if [[ "${1:-}" == "--import-keychain" ]]; then
  IMPORT_KEYCHAIN=1
elif [[ -n "${1:-}" ]]; then
  echo "Usage: $0 [--import-keychain]" >&2
  exit 1
fi

if [[ "$IMPORT_KEYCHAIN" == "1" && "$(uname)" != "Darwin" ]]; then
  echo "Importing into the Keychain only works on a Mac." >&2
  exit 1
fi

WORKDIR="$(mktemp -d)"
cleanup() {
  rm -rf "$WORKDIR"
}
trap cleanup EXIT

PASSWORD="$(openssl rand -base64 32 | tr -d '/+=\n' | cut -c1-24)"

cat > "$WORKDIR/pat-dev.cfg" <<'EOF'
[ req ]
distinguished_name = req_distinguished_name
x509_extensions = v3_codesign
prompt = no
[ req_distinguished_name ]
CN = PAT Development
O = PAT
[ v3_codesign ]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
EOF

openssl req -x509 -newkey rsa:2048 \
  -keyout "$WORKDIR/pat-dev.key" \
  -out "$WORKDIR/pat-dev.crt" \
  -days 3650 \
  -nodes \
  -config "$WORKDIR/pat-dev.cfg" \
  -extensions v3_codesign

openssl pkcs12 -export \
  -inkey "$WORKDIR/pat-dev.key" \
  -in "$WORKDIR/pat-dev.crt" \
  -out "$WORKDIR/pat-dev.p12" \
  -name "PAT Development" \
  -passout "pass:${PASSWORD}"

if [[ "$IMPORT_KEYCHAIN" == "1" ]]; then
  security import "$WORKDIR/pat-dev.p12" \
    -k "${HOME}/Library/Keychains/login.keychain-db" \
    -T /usr/bin/codesign \
    -P "$PASSWORD"
  echo "Imported PAT Development into the login keychain." >&2
fi

P12_BASE64="$(openssl base64 -A -in "$WORKDIR/pat-dev.p12")"

cat <<EOF

This printed a private key. Paste it only into the protected "release"
environment. Do not commit it, do not put it in repository secrets, and do
not leave this scrollback somewhere public.

If this printout leaks, run this script again, replace both environment
secrets, and grant Accessibility and Screen Recording on your Mac once more.
See SECURITY.md.

The certificate name is PAT Development. Keep this same certificate for every
release. A new certificate makes macOS ask for those permissions again.

Set up the environment once:

  1. Settings → Environments → New environment
     Name: release
  2. Required reviewers: add yourself. A release waits for that approval
     before it can read the certificate.
  3. Environment secrets (on "release", not repository secrets):

Name: MACOS_CERT_PASSWORD
Value:
${PASSWORD}

Name: MACOS_CERT_P12_BASE64
Value:
${P12_BASE64}

The key files from this run are deleted when the script exits.

EOF
