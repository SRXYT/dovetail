#!/usr/bin/env bash
# Format all D sources in the repository, or verify formatting with --check.
set -euo pipefail
cd "$(dirname "$0")/.."

check=0
if [[ "${1:-}" == "--check" ]]; then
    check=1
fi

files=()
while IFS= read -r f; do
    files+=("$f")
done < <(find src examples -name '*.d' -not -path '*/.dub/*' | sort)

if [[ ${#files[@]} -eq 0 ]]; then
    echo "format: no D sources found"
    exit 0
fi

if [[ $check -eq 1 ]]; then
    status=0
    for f in "${files[@]}"; do
        if ! diff -u "$f" <(dfmt "$f" | perl -pe 's/[ \t]+$//') >/dev/null 2>&1; then
            echo "not formatted: $f" >&2
            diff -u "$f" <(dfmt "$f" | perl -pe 's/[ \t]+$//') | head -40 >&2 || true
            status=1
        fi
    done
    exit $status
else
    dfmt --inplace "${files[@]}"
    # dfmt can leave whitespace on otherwise blank lines inside multiline
    # expressions; normalize trailing whitespace for clean diffs.
    perl -pi -e 's/[ \t]+$//' "${files[@]}"
fi
