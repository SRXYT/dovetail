#!/usr/bin/env bash
# Packages the showcase example as a macOS .app bundle.
#
# Usage: scripts/package-showcase.sh [output.app]
# Default output: <repo>/Showcase.app (gitignored).
set -euo pipefail
exec "$(dirname "$0")/package-example.sh" showcase Showcase "${1:-Showcase.app}" \
    tests/fonts/DejaVuSans.ttf tests/golden/shapes.png
