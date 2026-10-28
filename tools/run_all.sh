#!/usr/bin/env bash
# run_all.sh - what "make" runs: every test, every benchmark, then the results.
#
#   bash tools/run_all.sh             everything             (make, make all)
#   bash tools/run_all.sh --tests     only the tests         (make check)
#   bash tools/run_all.sh --results   only the benchmarks    (make results)
#
# The screen shows one line per step. Each step's full output goes to
# results/logs/<step>.log, and a failed step prints the end of its log.
# Results go to results/: summary.md (the tables for the report) and one
# .csv per benchmark run.
#
# Settings (environment variables; "make" passes its variables of the same
# name through):
#   LATENCIES="0 40"       extra memory delay, in cycles, for each Rocket run
#   MAX_CYCLES=300000000   give up a Rocket run after this many cycles
#   SPIKE=~/spike-dot8/bin/spike

set -u
cd "$(dirname "$0")/.."

MODE=all
case "${1:-}" in
    --tests) MODE=tests ;;
    --results) MODE=results ;;
    "") ;;
    *) echo "usage: bash tools/run_all.sh [--tests | --results]"; exit 2 ;;
esac

LATENCIES="${LATENCIES:-0 40}"
MAX_CYCLES="${MAX_CYCLES:-300000000}"
SPIKE="${SPIKE:-$HOME/spike-dot8/bin/spike}"
MAKE="${MAKE:-make}"
LOGS="results/logs"
mkdir -p "$LOGS"

failed=0
runs=()        # benchmark runs for summarize.py: name|label|log
skipped=()     # lines for the final report
notes=()

# step <label> <log> <text that must appear in the log, or ""> <command...>
step() {
    local label="$1" log="$2" pattern="$3"
    shift 3
    printf '  %-52s ' "$label"
    if "$@" > "$log" 2>&1 && { [ -z "$pattern" ] || grep -qE "$pattern" "$log"; }; then
        echo "PASS"
        return 0
    fi
    echo "FAIL"
    echo "      The last lines of $log:"
    tail -n 20 "$log" | sed 's/^/      | /'
    failed=1
    return 1
}

# Is Java installed? (Asked carefully on macOS, where a plain "java" with no
# Java installed opens an install pop-up.)
have_java() {
    if [ "$(uname -s)" = Darwin ]; then
        /usr/libexec/java_home >/dev/null 2>&1 && return 0
        command -v brew >/dev/null 2>&1 || return 1
        local v
        for v in openjdk@17 openjdk@21 openjdk; do
            [ -x "$(brew --prefix)/opt/$v/bin/java" ] && return 0
        done
        return 1
    fi
    java -version >/dev/null 2>&1
}

skip() {
    printf '  %-52s SKIPPED\n' "$1"
    skipped+=("Not run: $1
    $2")
}

# --- Tests -----------------------------------------------------------------

if [ "$MODE" != results ]; then
    echo "Tests"
    step "Coprocessor testbench, Icarus Verilog" "$LOGS/hw-icarus.log" \
        "ALL [0-9]+ CHECKS PASSED" "$MAKE" -C hw test
    step "Coprocessor testbench, Verilator" "$LOGS/hw-verilator.log" \
        "ALL [0-9]+ CHECKS PASSED" "$MAKE" -C hw verilator
    step "Benchmark answers, C model on this computer" "$LOGS/sw-host.log" \
        "ALL KERNELS MATCH" "$MAKE" -C sw host
    step "Benchmark compiles for RISC-V (both designs)" "$LOGS/sw-riscv.log" \
        "" bash -c "\"$MAKE\" -C sw riscv && \"$MAKE\" -C sw riscv DESIGN=baseline"
    step "Rocket simulation harness, with a stand-in core" "$LOGS/rocket-harness.log" \
        "HARNESS TEST PASSED" "$MAKE" -C rocket test
    echo
fi

if [ "$MODE" = tests ]; then
    if [ "$failed" = 0 ]; then
        echo "ALL TESTS PASSED. Run \"make\" for the benchmarks and the results tables."
        exit 0
    fi
    echo "SOME TESTS FAILED (see above)."
    exit 1
fi

# --- Benchmarks ------------------------------------------------------------

echo "Benchmarks"

if [ -x "$SPIKE" ]; then
    if step "Spike: instruction counts" "$LOGS/spike.log" \
        "ALL KERNELS MATCH" "$MAKE" -C sw spike SPIKE="$SPIKE"; then
        runs+=("spike|Spike|$LOGS/spike.log")
    fi
else
    skip "Spike: instruction counts" "Spike is not installed. ./setup.sh builds it."
fi

# The Rocket Verilog (rocket/generated/baseline and rocket/generated/dot8) is
# made on this computer by rocket/generate.sh, and made again whenever one of
# the files it is made from changes.
ROCKET_SOURCES="hw/Dot8RoCC.v rocket/Dot8Config.scala rocket/generate.sh rocket/make_wrapper.py"

verilog_ready() {
    local d f
    for d in baseline dot8; do
        [ -f "rocket/generated/$d/RocketTop.sv" ] || return 1
        for f in $ROCKET_SOURCES; do
            [ "$f" -nt "rocket/generated/$d/RocketTop.sv" ] && return 1
        done
    done
    return 0
}

if ! verilog_ready; then
    if have_java; then
        if ! step "Rocket Verilog, both designs (first time: ~15 minutes)" "$LOGS/rocket-verilog.log" \
            "" bash rocket/generate.sh; then
            skipped+=("Not run: Rocket before and after cycle counts
    Making the Rocket Verilog failed. Its full output: $LOGS/rocket-verilog.log")
        fi
    else
        skip "Rocket: before and after cycle counts" "Java is not installed, so the Rocket Verilog cannot be made.
    Run ./setup.sh (it installs Java), then make."
    fi
fi

if verilog_ready; then
    built=1
    step "Rocket simulator, stock core (first time: minutes)" "$LOGS/rocket-build-baseline.log" \
        "" "$MAKE" -C rocket sim DESIGN=baseline || built=0
    step "Rocket simulator, with dot8 (first time: minutes)" "$LOGS/rocket-build-dot8.log" \
        "" "$MAKE" -C rocket sim DESIGN=dot8 || built=0
    if [ "$built" = 1 ]; then
        for lat in $LATENCIES; do
            suffix=""
            desc=""
            if [ "$lat" != 0 ]; then
                suffix="-latency$lat"
                desc=", memory +$lat"
            fi
            if step "Before: stock Rocket$desc" "$LOGS/rocket-baseline$suffix.log" "ALL KERNELS RAN" \
                "$MAKE" -C sw rocket DESIGN=baseline ARGS="+latency=$lat +max-cycles=$MAX_CYCLES"; then
                runs+=("rocket-baseline$suffix|Before: stock Rocket$desc|$LOGS/rocket-baseline$suffix.log")
            fi
            if step "After: Rocket with dot8$desc" "$LOGS/rocket$suffix.log" "ALL KERNELS MATCH" \
                "$MAKE" -C sw rocket DESIGN=dot8 ARGS="+latency=$lat +max-cycles=$MAX_CYCLES"; then
                runs+=("rocket$suffix|After: Rocket with dot8$desc|$LOGS/rocket$suffix.log")
            fi
        done
    fi
fi

# --- Results ---------------------------------------------------------------

echo
if [ "${#runs[@]}" -gt 0 ]; then
    if ! python3 tools/summarize.py results "${runs[@]}"; then
        failed=1
    fi
else
    echo "No results tables yet: no benchmark run finished (see below)."
fi

echo
echo "======================================================================"
if [ "${#runs[@]}" -gt 0 ]; then
    echo "Results for the report:  results/summary.md"
    for r in "${runs[@]}"; do
        echo "  CSV:                   results/${r%%|*}.csv"
    done
fi
echo "Full output of every step: results/logs/"
for s in "${skipped[@]+"${skipped[@]}"}"; do
    echo
    echo "$s"
done
for n in "${notes[@]+"${notes[@]}"}"; do
    echo "$n"
done
echo
if [ "$failed" = 0 ] && [ "${#runs[@]}" -gt 0 ]; then
    echo "Everything that ran PASSED."
elif [ "$failed" = 0 ]; then
    echo "Everything that ran PASSED, but there are no results yet (see \"Not run\" above)."
else
    echo "SOMETHING FAILED (see the FAIL lines above)."
fi
echo "======================================================================"
exit "$failed"
