#!/usr/bin/env bash
# Builds a release PAT binary that contains both Apple Silicon and Intel.
# The binary path is the only line written to stdout. Progress goes to stderr.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "Building PAT for arm64 and x86_64." >&2
swift build -c release --product PAT --arch arm64 --arch x86_64 >&2
BIN="$(swift build -c release --product PAT --arch arm64 --arch x86_64 --show-bin-path 2>/dev/null | tail -n 1)/PAT"

if [[ ! -f "$BIN" ]]; then
  echo "The release build did not produce $BIN." >&2
  exit 1
fi

ARCHS="$(lipo -archs "$BIN" 2>/dev/null || true)"
echo "Architectures: ${ARCHS:-unknown}" >&2

needs_both() {
  printf '%s' "$1" | grep -q arm64 && printf '%s' "$1" | grep -q x86_64
}

if ! needs_both "$ARCHS"; then
  echo "Joining separate arm64 and x86_64 builds with lipo." >&2
  swift build -c release --product PAT --arch arm64 >&2
  swift build -c release --product PAT --arch x86_64 >&2
  ARM="$(swift build -c release --product PAT --arch arm64 --show-bin-path 2>/dev/null | tail -n 1)/PAT"
  X64="$(swift build -c release --product PAT --arch x86_64 --show-bin-path 2>/dev/null | tail -n 1)/PAT"
  mkdir -p "$ROOT/dist"
  BIN="$ROOT/dist/PAT"
  lipo -create "$ARM" "$X64" -output "$BIN"
  ARCHS="$(lipo -archs "$BIN")"
  echo "Architectures: $ARCHS" >&2
fi

if ! needs_both "$ARCHS"; then
  echo "PAT is still not a universal binary ($ARCHS)." >&2
  exit 1
fi

printf '%s\n' "$BIN"
