#!/usr/bin/env bash
# Compiles the vendored stb_image implementation into a static library and
# installs it into the Homebrew lib directory (linked as -ldgui_stb).
set -euo pipefail
cd "$(dirname "$0")/.."

LIB="third_party/stb/libdgui_stb.a"
OBJ="third_party/stb/dgui_stb.o"
SRC="src/dgui/internal/c/stb_image_impl.c"
HDR="src/dgui/internal/c/stb_image.h"
BREW_LIB="$(brew --prefix 2>/dev/null)/lib"
if [[ -z "$BREW_LIB" || ! -d "$BREW_LIB" ]]; then
    BREW_LIB="/opt/homebrew/lib"
fi
if [[ -f "$LIB" && -f "$BREW_LIB/libdgui_stb.a" && "$LIB" -nt "$SRC" && "$LIB" -nt "$HDR" ]]; then
    exit 0
fi
mkdir -p third_party/stb
cc -O2 -c "$SRC" -o "$OBJ"
ar rcs "$LIB" "$OBJ"
cp "$LIB" "$BREW_LIB/libdgui_stb.a"
