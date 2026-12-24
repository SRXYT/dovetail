#!/usr/bin/env bash
# Fetches the pinned wgpu-native prebuilt library for macOS arm64 (Tier 1).
#
# Headers are vendored under third_party/wgpu-native/include (MIT/Apache-2.0).
# The dylib is downloaded from the pinned GitHub release, verified by SHA-256,
# kept under third_party/wgpu-native/lib (gitignored) and installed into the
# Homebrew library directory so built binaries resolve it via the existing
# /opt/homebrew/lib rpath. Idempotent; safe to run on every check.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="v29.0.1.1"
ZIP_NAME="wgpu-macos-aarch64-release.zip"
URL="https://github.com/gfx-rs/wgpu-native/releases/download/${VERSION}/${ZIP_NAME}"
SHA256="a5797a37b1adf720bcd5dcffb291edbbd5b7b14be0a3874c28e6393a655a7a3e"
DEST="third_party/wgpu-native/lib/libwgpu_native.dylib"

BREW_LIB="$(brew --prefix 2>/dev/null)/lib"
if [[ -z "$BREW_LIB" || ! -d "$BREW_LIB" ]]; then
    BREW_LIB="/opt/homebrew/lib"
fi

BREW_INCLUDE="$(dirname "$BREW_LIB")/include/webgpu"

if [[ ! -f "$DEST" || ! -f "$BREW_LIB/libwgpu_native.dylib" ]]; then
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' EXIT
    curl -fsSL "$URL" -o "$tmp/$ZIP_NAME"
    echo "$SHA256  $tmp/$ZIP_NAME" | shasum -a 256 -c - >/dev/null
    unzip -q -o "$tmp/$ZIP_NAME" -d "$tmp/extract"
    mkdir -p "$(dirname "$DEST")" third_party/wgpu-native/include/webgpu
    cp "$tmp/extract/lib/libwgpu_native.dylib" "$DEST"
    cp "$tmp/extract/include/webgpu/webgpu.h" "$tmp/extract/include/webgpu/wgpu.h" \
        third_party/wgpu-native/include/webgpu/
    cp "$DEST" "$BREW_LIB/libwgpu_native.dylib"
    echo "wgpu-native ${VERSION} dylib installed into ${BREW_LIB}"
fi

# Headers are vendored in third_party and installed next to the other
# Homebrew headers so every package (including path-dependency examples)
# resolves the absolute include path in dub.json.
mkdir -p "$BREW_INCLUDE"
cp third_party/wgpu-native/include/webgpu/webgpu.h \
    third_party/wgpu-native/include/webgpu/wgpu.h "$BREW_INCLUDE/"
