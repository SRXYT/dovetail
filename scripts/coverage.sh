#!/usr/bin/env bash
# Runs the unit tests with D coverage instrumentation and reports line coverage
# per module. Fails if total executable-line coverage is below COVERAGE_MIN.
set -euo pipefail
cd "$(dirname "$0")/.."

DC="${DC:-ldc2}"
MIN="${COVERAGE_MIN:-90}"

dub test --compiler="$DC" --coverage >/dev/null

# DMD/LDC coverage files (.lst) mark each source line as:
#   "    123|source"  executed line (count > 0)
#   "      0|source"  executable but not executed
#   "       |source"  not executable
#   "  #####|source"  unreachable/unexecuted block marker
awk -v min="$MIN" '
function report(   pct) {
    if (file == "") return
    pct = (exec_lines > 0) ? (100.0 * hit_lines / exec_lines) : 100.0
    printf "%-55s %4d/%4d %6.1f%%\n", file, hit_lines, exec_lines, pct
    total_hit += hit_lines
    total_exec += exec_lines
    files++
}
FNR == 1 {
    report()
    file = FILENAME
    sub(/^src-dovetail-/, "", file)
    sub(/\.lst$/, "", file)
    gsub(/-/, "/", file)
    hit_lines = 0
    exec_lines = 0
}
{
    bar = index($0, "|")
    if (bar == 0) next
    count = substr($0, 1, bar - 1)
    gsub(/[ \t]/, "", count)
    if (count == "") next
    exec_lines++
    if (count != "#####" && (count + 0) > 0) hit_lines++
}
END {
    report()
    total_pct = (total_exec > 0) ? (100.0 * total_hit / total_exec) : 0.0
    printf "TOTAL (%d modules): %d/%d = %.1f%% (minimum %.1f%%)\n", files, total_hit, total_exec, total_pct, min
    if (total_pct < min) {
        printf "coverage below minimum\n" > "/dev/stderr"
        exit 1
    }
}
' *.lst

rm -f ./*.lst
