#!/bin/sh
# Builds the Blood `cbz_shrink` package for WebAssembly and copies the module
# next to the static web app so Web/ can be served directly.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
PKG="$ROOT/Blood/CbzShrink"
OUT_DIR="$ROOT/Blood/build/wasm"
OUT_WASM="$OUT_DIR/cbz_shrink.wasm"
WEB_WASM="$ROOT/Web/cbz_shrink.wasm"

if [ -z "${BLOOD:-}" ]; then
  if command -v blood >/dev/null 2>&1; then
    BLOOD=$(command -v blood)
  elif [ -x "$HOME/.blood/bin/blood" ]; then
    BLOOD="$HOME/.blood/bin/blood"
  else
    echo "blood compiler not found; install it or set BLOOD=/path/to/blood" >&2
    exit 1
  fi
fi

mkdir -p "$OUT_DIR" "$ROOT/Web"
cd "$PKG"

# Blood v0.0.19's WebAssembly backend crashes in instruction selection on the
# image package's SIMD128 path; disabling SIMD128 keeps the module buildable.
BLOOD_CPU=-mno-simd128 "$BLOOD" build cbz_shrink \
  --target wasm32-unknown-unknown \
  --emit cdylib \
  --release \
  -o "$OUT_WASM"

cp "$OUT_WASM" "$WEB_WASM"
echo "ok: built $WEB_WASM"
