#!/usr/bin/env bash
# Packages the editor example as a macOS .app bundle.
#
# Usage: scripts/package-editor.sh [output.app]
# Default output: <repo>/Editor.app (gitignored).
set -euo pipefail
exec "$(dirname "$0")/package-example.sh" editor Editor "${1:-Editor.app}"
