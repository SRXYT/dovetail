#!/usr/bin/env bash
# Local quality gates. Keep this in sync with .github/workflows/ci.yml.
set -euo pipefail
cd "$(dirname "$0")/.."

DC="${DC:-ldc2}"

# Ensure the pinned wgpu-native dylib is available for the GPU backend.
scripts/fetch-wgpu.sh

echo "==> format check (dfmt)"
scripts/format.sh --check

echo "==> lint (dscanner --styleCheck)"
dscanner --styleCheck src examples

echo "==> unit tests (dub test)"
dub test --compiler="$DC"

echo "==> library builds (without and with the GPU renderer)"
dub build --compiler="$DC"
dub build --config=wgpu --compiler="$DC"

echo "==> example builds"
for example in examples/*/; do
    if [[ -f "${example}dub.json" ]]; then
        echo "  -> $example"
        (cd "$example" && dub build --compiler="$DC")
    fi
done

if [[ "${DOVETAIL_SMOKE:-0}" == "1" ]]; then
    echo "==> hello smoke run (3 frames)"
    (cd examples/hello && ./hello --frames=3)
fi

echo "all checks passed"
