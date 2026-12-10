#!/bin/bash
# Core/tests/perf/run.sh — scale bounds: workloads that are O(n) with the array
# key index (V1) and O(n^2) without it. Each must finish within its bound
# natively (a quadratic one takes 10-100x longer). Their results are
# checked against PHP by tinker:arrays-index (Core/tests/cases); this only times.
# Under an emulator (RUNNER set, e.g. qemu) the timings mean nothing: skipped.
#
#   Core/tests/perf/run.sh             BIN=<test host> (`ingot test` sets it; in the
#                                      framework repository: make bin-path)
HERE=$(cd "$(dirname "$0")/../.." && pwd -P) || exit 1
if [ -z "${BIN:-}" ] && [ -f "$HERE/../framework.mk" ]; then
    BIN=$(cd "$HERE/.." && pwd -P)/$(make -s -C "$HERE/.." bin-path)
fi
[ -n "${BIN:-}" ] || { echo "tests/perf/run.sh: set BIN= (or run \`ingot test\`)"; exit 1; }
case $BIN in /*) ;; *) BIN=$(pwd -P)/$BIN ;; esac
[ -x "$BIN" ] || { echo "no binary at $BIN (run make first)"; exit 1; }
if [ -n "${RUNNER:-}" ]; then
    echo "  perf: skipped under $RUNNER (emulated timings)"; exit 0
fi

pass=0; fail=0
# check <label> <bound ms> <expected output> <expression>
check() {
    local s e ms out
    s=$(date +%s%N)
    out=$("$BIN" tinker --execute="$4" 2>&1 < /dev/null)
    e=$(date +%s%N); ms=$(( (e - s) / 1000000 ))
    if [ "$out" = "$3" ] && [ $ms -le $2 ]; then
        pass=$((pass + 1)); printf '  \033[32m✓\033[0m %-34s %5d ms (bound %d)\n' "$1" $ms $2
    else
        fail=$((fail + 1)); printf '  \033[31m✗\033[0m %-34s %5d ms (bound %d) → %s\n' "$1" $ms $2 "$out"
    fi
}

check "200k string-keyed inserts"   1000 200000 '(function () { $o = []; foreach (range(1, 200000) as $i) { $o["k" . $i] = $i; } return count($o); })()'
check "200k int-keyed inserts"      1000 200000 '(function () { $o = []; foreach (range(1, 200000) as $i) { $o[$i * 3] = $i; } return count($o); })()'
check "200k overwrites"             1000 200000 '(function () { $o = []; foreach (range(1, 100000) as $i) { $o["k" . $i] = 0; } foreach (range(1, 100000) as $i) { $o["k" . $i] = $i; } return count($o) * 2; })()'
check "array_map 200k"              1000 200000 'count(array_map(fn ($x) => $x + 1, range(1, 200000)))'
check "array_filter 200k"           1000 100000 'count(array_filter(range(1, 200000), fn ($x) => $x % 2))'
check "collect()->map 200k"         1000 200000 'collect(range(1, 200000))->map(fn ($x) => $x * 2)->count()'

echo
echo "  $pass passed, $fail failed  ($BIN)"
[ $fail -eq 0 ]
