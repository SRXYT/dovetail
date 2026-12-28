#!/usr/bin/env bash
# Compiles the vendored stb_image implementation into a static library and
# installs it into the Homebrew lib directory (linked as -ldovetail_stb).
set -euo pipefail
cd "$(dirname "$0")/.."

LIB="third_party/stb/libdovetail_stb.a"
OBJ="third_party/stb/dovetail_stb.o"
SRC="src/dovetail/internal/c/stb_image_impl.c"
HDR="src/dovetail/internal/c/stb_image.h"
BREW_LIB="$(brew --prefix 2>/dev/null)/lib"
if [[ -z "$BREW_LIB" || ! -d "$BREW_LIB" ]]; then
    BREW_LIB="/opt/homebrew/lib"
fi
if [[ -f "$LIB" && -f "$BREW_LIB/libdovetail_stb.a" && "$LIB" -nt "$SRC" && "$LIB" -nt "$HDR" ]]; then
    exit 0
fi
mkdir -p third_party/stb
cc -O2 -c "$SRC" -o "$OBJ"
ar rcs "$LIB" "$OBJ"
cp "$LIB" "$BREW_LIB/libdovetail_stb.a"
