#!/usr/bin/env bash
# Installs Dovetail the way an application gets it from the DUB registry: from
# a zip of the committed files, into an empty package folder. Then builds and
# runs an application that depends on it. Needs only the Homebrew libraries.
#
# Usage: scripts/test-package.sh [wgpu]
#   wgpu  also builds the application with the GPU renderer; needs
#         scripts/fetch-wgpu.sh
set -euo pipefail
cd "$(dirname "$0")/.."

DC="${DC:-ldc2}"
VERSION="$(sed -n 's/^enum dovetailVersion = "\(.*\)";/\1/p' src/dovetail/package.d)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/registry" "$WORK/app/source"
git archive --format=zip --prefix="dovetail-$VERSION/" \
    -o "$WORK/registry/dovetail-$VERSION.zip" HEAD

# A separate DUB_HOME keeps the user's own packages out of the test.
export DUB_HOME="$WORK/dub"

cat > "$WORK/app/source/app.d" <<'D'
import dovetail;
import std.algorithm : canFind;
import std.stdio : writeln;

void main(string[] args)
{
    auto tester = WidgetTester(Theme.dark(FontBook.system(), "system"), Size(200, 100));
    int clicks;
    tester.pumpWidget(new Align(new Button("Press", () { clicks++; })));
    tester.tapWidget((Widget w) => cast(Button) w !is null);
    assert(clicks == 1);
    const image = decodeImage(cast(immutable(ubyte)[]) import("shapes.png"));
    assert(image.width > 0);
    assert(RendererRegistry.backends.canFind("wgpu") == (args.length > 1));
    writeln("dovetail ", dovetailVersion, ": ", RendererRegistry.backends);
}
D

# Builds and runs the application with the given extra settings and arguments.
run_app() {
    cat > "$WORK/app/dub.json" <<JSON
{
    "name": "app",
    "targetType": "executable",
    "stringImportPaths": ["$PWD/tests/golden"],
    $1
    "dependencies": { "dovetail": "~>$VERSION" }
}
JSON
    (cd "$WORK/app" && dub run --quiet --skip-registry=standard \
        --registry="file://$WORK/registry" --compiler="$DC" -- ${2:-})
}

echo "==> package install (default)"
run_app ""
if otool -L "$WORK/app/app" | grep -q wgpu; then
    echo "the default configuration must not link wgpu" >&2
    exit 1
fi

if [[ "${1:-}" == "wgpu" ]]; then
    echo "==> package install (wgpu)"
    run_app '"subConfigurations": { "dovetail": "wgpu" },' wgpu
fi
echo "package test passed"
