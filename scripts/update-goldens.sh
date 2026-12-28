#!/usr/bin/env bash
# Regenerates golden images under tests/golden/ from the renderer.
# Run after intentional rendering/text changes, inspect the PNG diffs, then
# commit both the goldens and the code change.
set -euo pipefail
cd "$(dirname "$0")/.."

DC="${DC:-ldc2}"
DOVETAIL_UPDATE_GOLDENS=1 dub test --compiler="$DC"
echo "golden images updated; inspect tests/golden/ and commit intentional changes"
