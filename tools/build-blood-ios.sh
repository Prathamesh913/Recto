#!/bin/sh
# Builds the Blood `cbz_shrink` package as an iOS arm64 static library that the
# Recto app links through Sources/CRectoCbzShrink.
#
# On macOS Blood uses Apple's libtool and the selected Xcode SDK. On a Linux
# host (the xtool development setup) Blood needs an Apple-compatible libtool,
# so the build runs in an unprivileged mount namespace that overlays
# tools/blood/libtool-shim.sh onto /usr/bin/libtool for that process only.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
PKG="$ROOT/Blood/CbzShrink"
OUT_DIR="$ROOT/Blood/build/ios"
OUT_LIB="$OUT_DIR/libcbz_shrink.a"
OUT_HEADER="$OUT_DIR/cbz_shrink.h"
SHIM="$ROOT/tools/blood/libtool-shim.sh"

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

mkdir -p "$OUT_DIR"

if [ "$(uname -s)" = "Darwin" ]; then
  cd "$PKG"
  exec "$BLOOD" build cbz_shrink \
    --emit staticlib \
    --target ios-arm64 \
    --emit-header "$OUT_HEADER" \
    -o "$OUT_LIB"
fi

if [ -z "${IOS_SDK:-}" ]; then
  IOS_SDK=$(find \
    "$HOME/.config/swiftpm/swift-sdks" \
    "$HOME/.swiftpm/swift-sdks" \
    -type d -name 'iPhoneOS*.sdk' 2>/dev/null | sort -V | tail -n 1)
fi
if [ -z "${IOS_SDK:-}" ] || [ ! -d "$IOS_SDK" ]; then
  echo "iPhoneOS SDK not found; set IOS_SDK=/path/to/iPhoneOS.sdk" >&2
  exit 1
fi
if [ ! -e /usr/bin/libtool ]; then
  echo "/usr/bin/libtool is missing; the Linux Blood shim has nowhere to bind" >&2
  exit 1
fi

cd "$PKG"
exec unshare -rm sh -c '
  mount --bind "$1" /usr/bin/libtool || exit 1
  shift
  exec env BLOOD_IOS_SDK="$1" "$2" build cbz_shrink \
    --emit staticlib \
    --target ios-arm64 \
    --emit-header "$3" \
    -o "$4"
' sh "$SHIM" "$IOS_SDK" "$BLOOD" "$OUT_HEADER" "$OUT_LIB"
