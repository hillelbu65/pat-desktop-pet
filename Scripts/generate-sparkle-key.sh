#!/usr/bin/env bash
# Writes a Sparkle Ed25519 seed for the release environment secret
# SPARKLE_EDDSA_PRIVATE_KEY. Prints only the public key (SUPublicEDKey).
# The release job derives that public key from the secret before it signs.
# Run this on a Mac. Do not commit the seed file.

set -euo pipefail

out="${1:-sparkle-eddsa-seed}"
if [[ -e "$out" ]]; then
  echo "Refusing to overwrite $out" >&2
  exit 1
fi

umask 077
swift - "$out" <<'SWIFT'
import CryptoKit
import Foundation
let path = CommandLine.arguments[1]
let key = Curve25519.Signing.PrivateKey()
try key.rawRepresentation.base64EncodedString().write(toFile: path, atomically: true, encoding: .utf8)
print(key.publicKey.rawRepresentation.base64EncodedString())
SWIFT
chmod 600 "$out"
echo "Public key is above. Put the contents of $out into the release environment as SPARKLE_EDDSA_PRIVATE_KEY. Do not commit that file." >&2
