#!/usr/bin/env bash
# Builds an example in release mode and packages it as a macOS .app bundle.
#
# Usage: scripts/package-example.sh EXAMPLE NAME [output.app] [RESOURCE...]
#   EXAMPLE   folder below examples/, also the name of its executable
#   NAME      name of the application
#   RESOURCE  files to copy into Contents/Resources
# Default output: <repo>/NAME.app (gitignored).
set -euo pipefail
cd "$(dirname "$0")/.."

EXAMPLE="$1"
NAME="$2"
APP="${3:-$NAME.app}"
shift "$(( $# < 3 ? $# : 3 ))"

(cd "examples/$EXAMPLE" && dub build -b release --compiler=ldc2)

OPTIONS=()
for resource in "$@"; do
    OPTIONS+=(--resource "$resource")
done
scripts/bundle-macos.sh \
    --executable "examples/$EXAMPLE/$EXAMPLE" \
    --name "Dovetail $NAME" \
    --id "com.dovetail.$EXAMPLE" \
    --version "$(sed -n 's/^enum dovetailVersion = "\(.*\)";/\1/p' src/dovetail/package.d)" \
    --icon docs/logo/dovetail.png \
    --output "$APP" \
    ${OPTIONS[@]+"${OPTIONS[@]}"}
