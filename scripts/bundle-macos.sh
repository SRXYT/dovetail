#!/usr/bin/env bash
# Turns an executable that uses Dovetail into a macOS .app bundle that carries
# its own libraries, so it runs on a Mac without Homebrew.
#
# Usage: scripts/bundle-macos.sh --executable FILE --name NAME --id ID [OPTION...]
#   --executable FILE   the built program (use a release build)
#   --name NAME         the name people see, such as "My App"
#   --id ID             a unique identifier, such as com.example.myapp
#   --version VERSION   the version of your application (default: 1.0.0)
#   --icon FILE         an .icns file, or a square PNG, ideally 1024x1024
#   --resource PATH     a file or folder to copy into Contents/Resources; repeatable
#   --output APP        where to write the bundle (default: NAME.app)
#   --sign IDENTITY     a "Developer ID Application" identity from your keychain
#                       (default: an ad-hoc signature, enough for your own Mac)
#
# The bundle needs at least the macOS version that its libraries were built for.
# Homebrew builds them for the macOS version it runs on.
set -euo pipefail

SCRIPTS="$(cd "$(dirname "$0")" && pwd)"

fail() {
    echo "bundle-macos: $1" >&2
    exit 1
}

EXECUTABLE="" NAME="" ID="" VERSION="1.0.0" ICON="" APP="" IDENTITY="-"
RESOURCES=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        -h | --help)
            sed -n '2,/^set -/s/^# \{0,1\}//p' "$0"
            exit 0
            ;;
        --executable | --name | --id | --version | --icon | --resource | --output | --sign)
            [[ -n "${2:-}" ]] || fail "$1 needs a value"
            ;;
        *) fail "unknown option $1 (see --help)" ;;
    esac
    case "$1" in
        --executable) EXECUTABLE="$2" ;;
        --name) NAME="$2" ;;
        --id) ID="$2" ;;
        --version) VERSION="$2" ;;
        --icon) ICON="$2" ;;
        --resource) RESOURCES+=("$2") ;;
        --output) APP="$2" ;;
        --sign) IDENTITY="$2" ;;
    esac
    shift 2
done

[[ -n "$EXECUTABLE" && -n "$NAME" && -n "$ID" ]] \
    || fail "--executable, --name and --id are required (see --help)"
[[ -f "$EXECUTABLE" && -x "$EXECUTABLE" ]] || fail "not an executable: $EXECUTABLE"
[[ "$NAME" != */* ]] || fail "the name must not contain a slash"
[[ "$ID" =~ ^[A-Za-z0-9.-]+$ ]] || fail "the id may contain only letters, digits, '.' and '-'"
[[ -z "$ICON" || -f "$ICON" ]] || fail "no such icon: $ICON"
for resource in ${RESOURCES[@]+"${RESOURCES[@]}"}; do
    [[ -e "$resource" ]] || fail "no such resource: $resource"
done

APP="${APP:-$NAME.app}"
[[ "$APP" == *.app ]] || fail "the output must end in .app"
# Only ever replace an earlier bundle, never some other folder.
if [[ -e "$APP" && ! -f "$APP/Contents/Info.plist" ]]; then
    fail "$APP exists and is not an application bundle"
fi

# Build next to the output, so that a failure leaves an earlier bundle alone.
STAGE="$(mktemp -d "$(dirname "$APP")/.bundle-XXXXXX")"
trap 'rm -rf "${STAGE:?}"' EXIT
BUNDLE="$STAGE/bundle.app"
CONTENTS="$BUNDLE/Contents"
FRAMEWORKS="$CONTENTS/Frameworks"
LICENSES="$CONTENTS/Resources/Licenses"
mkdir -p "$CONTENTS/MacOS" "$FRAMEWORKS" "$LICENSES"
PROGRAM="$(basename "$EXECUTABLE")"
BINARY="$CONTENTS/MacOS/$PROGRAM"
cp "$EXECUTABLE" "$BINARY"
chmod u+w "$BINARY"

# ---- Libraries ------------------------------------------------------------

# The libraries that a file links, without those that are part of macOS.
linked_libraries() {
    otool -L "$1" | tail -n +2 | sed -E 's/^[[:space:]]+(.*) \(compat.*$/\1/' \
        | grep -Ev '^(/usr/lib/|/System/)' || true
}

search_paths() {
    otool -l "$1" | awk '/cmd LC_RPATH/ { found = 1 }
        found && $1 == "path" { sub(/^ *path /, ""); sub(/ \(offset.*$/, ""); print; found = 0 }'
}

# Prints the file that REFERENCE means when FILE links it.
resolve() {
    local reference="$1" file="$2" folder candidate=""
    case "$reference" in
        @rpath/*)
            while IFS= read -r folder; do
                folder="${folder/#@loader_path/$(dirname "$file")}"
                folder="${folder/#@executable_path/$(dirname "$EXECUTABLE")}"
                candidate="$folder/${reference#@rpath/}"
                [[ -f "$candidate" ]] && break
                candidate=""
            done < <(search_paths "$file"; search_paths "$EXECUTABLE"; dirname "$file")
            ;;
        @loader_path/*) candidate="$(dirname "$file")/${reference#@loader_path/}" ;;
        @executable_path/*) candidate="$(dirname "$EXECUTABLE")/${reference#@executable_path/}" ;;
        *) candidate="$reference" ;;
    esac
    [[ -n "$candidate" && -f "$candidate" ]] || fail "cannot find $reference, linked by $file"
    # Follow links, so that two names for one library give one copy.
    (
        cd "$(dirname "$candidate")"
        candidate="$(basename "$candidate")"
        while [[ -L "$candidate" ]]; do
            candidate="$(readlink "$candidate")"
            cd "$(dirname "$candidate")"
            candidate="$(basename "$candidate")"
        done
        echo "$(pwd -P)/$candidate"
    )
}

# Copies the license of a Homebrew library, and notes where its source is.
add_license() {
    local keg="$1" package formula file
    while [[ "$keg" != "/" && ! -d "$keg/.brew" ]]; do keg="$(dirname "$keg")"; done
    if [[ "$keg" == "/" ]]; then
        echo "warning: no license information for $1; add it to the bundle yourself" >&2
        return 0
    fi
    package="$(basename "$(dirname "$keg")")"
    # A package can have several libraries.
    if grep -q "^$package " "$LICENSES/LIBRARIES.txt"; then return 0; fi
    formula="$keg/.brew/$package.rb"
    {
        echo "$package $(basename "$keg")"
        [[ ! -f "$formula" ]] || sed -nE \
            -e 's/^  homepage "(.*)"/  Home page: \1/p' \
            -e 's/^  url "([^"]*)".*/  Source: \1/p' \
            -e 's/^  license "(.*)"/  License: \1/p' "$formula"
        echo
    } >> "$LICENSES/LIBRARIES.txt"
    while IFS= read -r file; do
        mkdir -p "$LICENSES/$package"
        cp "$file" "$LICENSES/$package/"
    done < <(find "$keg" -maxdepth 1 -type f \( -iname 'licen*' -o -iname 'copying*' \))
}

cat > "$LICENSES/LIBRARIES.txt" <<'TEXT'
This application includes the libraries below, unmodified apart from the paths
by which they find each other. They are separate files in Contents/Frameworks
and can be replaced. Portions of this software are copyright (c) The FreeType
Project (www.freetype.org). All rights reserved.

TEXT
mkdir "$LICENSES/dovetail"
cp "$SCRIPTS/../LICENSE" "$SCRIPTS/../THIRD_PARTY_LICENSES.md" "$LICENSES/dovetail/"

# Walk the libraries breadth first. Each original goes on the list once.
SOURCES=("$EXECUTABLE")
COPIES=("$BINARY")
index=0
while [[ $index -lt ${#SOURCES[@]} ]]; do
    source="${SOURCES[$index]}"
    copy="${COPIES[$index]}"
    index=$((index + 1))
    own_id="$(otool -D "$source" | tail -n +2)"
    changes=()
    while IFS= read -r reference; do
        [[ -n "$reference" && "$reference" != "$own_id" ]] || continue
        library="$(resolve "$reference" "$source")"
        name="$(basename "$library")"
        changes+=(-change "$reference" "@executable_path/../Frameworks/$name")
        known=""
        for original in "${SOURCES[@]}"; do
            if [[ "$original" == "$library" ]]; then known=1; fi
        done
        [[ -z "$known" ]] || continue
        [[ ! -e "$FRAMEWORKS/$name" ]] || fail "two different libraries are named $name"
        cp "$library" "$FRAMEWORKS/$name"
        chmod u+w "$FRAMEWORKS/$name"
        SOURCES+=("$library")
        COPIES+=("$FRAMEWORKS/$name")
        if [[ "$name" == libwgpu_native* ]]; then
            mkdir -p "$LICENSES/wgpu-native"
            cp "$SCRIPTS"/../third_party/wgpu-native/LICENSE.* "$LICENSES/wgpu-native/"
            printf '%s\n' "wgpu-native" "  Source: https://github.com/gfx-rs/wgpu-native" \
                "  License: MIT OR Apache-2.0" "" >> "$LICENSES/LIBRARIES.txt"
        else
            add_license "$library"
        fi
    done < <(linked_libraries "$source")
    [[ -z "$own_id" ]] || changes+=(-id "@executable_path/../Frameworks/$(basename "$copy")")
    while IFS= read -r folder; do
        [[ -z "$folder" ]] || changes+=(-delete_rpath "$folder")
    done < <(search_paths "$copy" | sort -u)
    if [[ ${#changes[@]} -gt 0 ]]; then
        # Its warning that the signature is now invalid is expected; the bundle
        # is signed below.
        output="$(install_name_tool "${changes[@]}" "$copy" 2>&1)" \
            || fail "cannot change $(basename "$copy"): $output"
    fi
done

# Nothing may point outside the bundle and macOS, or it would only work here.
for copy in "${COPIES[@]}"; do
    outside="$(linked_libraries "$copy" | grep -v '^@executable_path/../Frameworks/' || true)"
    [[ -z "$outside" ]] || fail "$(basename "$copy") still links $outside"
done

# The newest macOS version that any part was built for.
MINIMUM="$(for copy in "${COPIES[@]}"; do otool -l "$copy"; done \
    | awk '$1 == "cmd" { last = $2 }
        $1 == "minos" || (last == "LC_VERSION_MIN_MACOSX" && $1 == "version") { print $2 }' \
    | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)"

# ---- Resources and Info.plist ---------------------------------------------

for resource in ${RESOURCES[@]+"${RESOURCES[@]}"}; do
    cp -R "${resource%/}" "$CONTENTS/Resources/"
done

PLIST="$CONTENTS/Info.plist"
plutil -create xml1 "$PLIST"
set_string() { plutil -insert "$1" -string "$2" "$PLIST"; }
set_string CFBundleDevelopmentRegion en
set_string CFBundleDisplayName "$NAME"
set_string CFBundleExecutable "$PROGRAM"
set_string CFBundleIdentifier "$ID"
set_string CFBundleInfoDictionaryVersion 6.0
set_string CFBundleName "$NAME"
set_string CFBundlePackageType APPL
set_string CFBundleShortVersionString "$VERSION"
set_string CFBundleVersion "$VERSION"
set_string LSMinimumSystemVersion "$MINIMUM"
set_string NSPrincipalClass NSApplication
plutil -insert NSHighResolutionCapable -bool true "$PLIST"

if [[ "$ICON" == *.icns ]]; then
    cp "$ICON" "$CONTENTS/Resources/AppIcon.icns"
elif [[ -n "$ICON" ]]; then
    ICONS="$STAGE/AppIcon.iconset"
    mkdir "$ICONS"
    for size in 16 32 128 256 512; do
        double=$((size * 2))
        sips -z $size $size "$ICON" --out "$ICONS/icon_${size}x$size.png" >/dev/null
        sips -z $double $double "$ICON" --out "$ICONS/icon_${size}x$size@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONS" -o "$CONTENTS/Resources/AppIcon.icns"
fi
[[ -z "$ICON" ]] || set_string CFBundleIconFile AppIcon

# ---- Signature ------------------------------------------------------------

# Apple requires the hardened runtime and a timestamp for notarization. Ad-hoc
# signatures go without: the hardened runtime rejects libraries without a team.
SIGN=(codesign --force --sign "$IDENTITY")
[[ "$IDENTITY" == "-" ]] || SIGN+=(--options runtime --timestamp)
for item in "$FRAMEWORKS"/*.dylib "$BUNDLE"; do
    [[ -e "$item" ]] || continue
    output="$("${SIGN[@]}" "$item" 2>&1)" || fail "cannot sign $(basename "$item"): $output"
done
codesign --verify --deep --strict "$BUNDLE"

[[ ! -e "$APP" ]] || rm -rf "${APP:?}"
mv "$BUNDLE" "$APP"
echo "bundled: $APP ($((${#COPIES[@]} - 1)) libraries, $(du -sh "$APP" | cut -f1 | tr -d ' ')," \
    "macOS $MINIMUM or newer)"
