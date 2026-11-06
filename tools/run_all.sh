#!/usr/bin/env bash
# run_all.sh - what "make" runs: every test, every benchmark, then the results.
#
#   bash tools/run_all.sh             everything             (make, make all)
#   bash tools/run_all.sh --tests     only the tests         (make check)
#   bash tools/run_all.sh --results   only the benchmarks    (make results)
#
# The screen shows one line per quick step. The long steps (Spike, the Rocket
# Verilog, the Rocket simulators) also show their progress as it happens:
# each kernel's result as it finishes, a "still working" line every 30
# seconds, and how long the step took. Each step's full output goes to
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

# live_step <label> <log> <text that must appear, or ""> <lines to show> <command...>
#
# For the long steps (Spike, making the Rocket Verilog, building and running
# the Rocket simulators). Like step, but the screen shows, as they happen,
# the log lines that match <lines to show> (for the benchmark runs: each
# kernel's row as it finishes), plus a "still working" line every 30 seconds,
# and the time the step took. So a long step never looks stuck.
live_step() {
    local label="$1" log="$2" pattern="$3" show="$4"
    shift 4
    local start=$SECONDS
    printf '  %s\n' "$label"
    (
        while sleep 30; do
            t=$((SECONDS - start))
            printf '      ... still working (%d min %02d s)\n' $((t / 60)) $((t % 60))
        done
    ) &
    local ticker=$!
    "$@" 2>&1 | tee "$log" | grep --line-buffered -E "$show" | while IFS= read -r line; do
        printf '      | %s\n' "$line"
    done
    local rc=${PIPESTATUS[0]}
    kill "$ticker" 2>/dev/null
    wait "$ticker" 2>/dev/null
    local t=$((SECONDS - start))
    local took
    took="$(printf '%d min %02d s' $((t / 60)) $((t % 60)))"
    if [ "$rc" = 0 ] && { [ -z "$pattern" ] || grep -qE "$pattern" "$log"; }; then
        printf '      PASS (%s)\n' "$took"
        return 0
    fi
    printf '      FAIL (%s)\n' "$took"
    echo "      The last lines of $log:"
    tail -n 20 "$log" | sed 's/^/      | /'
    failed=1
    return 1
}

# Which log lines the long steps show on screen.
SHOW_BENCH='^(Pass |kernel |dot |gemv |gemm |conv3x3 |fir |mlp |Digit network|TRAP|\[sim\]|%Error|ALL KERNELS|[0-9]+ KERNEL)'
SHOW_VERILOG='^(==>|ERROR)|rror'
SHOW_BUILD='%Error|error:'
SHOW_LAYOUT='^(Error|ERROR)|Total cell area|slack \(|pdk.syn.tcl:|dot8.syn.tcl: wrote|dot8.apr.tcl:|do_block_floorplan:|APRDriver, starting|APR checks:|APR FAILED|dump_block_image:|could not get a license|^Layout:'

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
    if live_step "Spike: instruction counts" "$LOGS/spike.log" \
        "ALL KERNELS MATCH" "$SHOW_BENCH" "$MAKE" -C sw spike SPIKE="$SPIKE"; then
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
        if ! live_step "Rocket Verilog, both designs (first time: ~15 minutes)" "$LOGS/rocket-verilog.log" \
            "" "$SHOW_VERILOG" bash rocket/generate.sh; then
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
    live_step "Rocket simulator, stock core (first time: minutes)" "$LOGS/rocket-build-baseline.log" \
        "" "$SHOW_BUILD" "$MAKE" -C rocket sim DESIGN=baseline || built=0
    live_step "Rocket simulator, with dot8 (first time: minutes)" "$LOGS/rocket-build-dot8.log" \
        "" "$SHOW_BUILD" "$MAKE" -C rocket sim DESIGN=dot8 || built=0
    if [ "$built" = 1 ]; then
        for lat in $LATENCIES; do
            suffix=""
            desc=""
            if [ "$lat" != 0 ]; then
                suffix="-latency$lat"
                desc=", memory +$lat"
            fi
            if live_step "Before: stock Rocket$desc" "$LOGS/rocket-baseline$suffix.log" "ALL KERNELS RAN" \
                "$SHOW_BENCH" "$MAKE" -C sw rocket DESIGN=baseline ARGS="+latency=$lat +max-cycles=$MAX_CYCLES"; then
                runs+=("rocket-baseline$suffix|Before: stock Rocket$desc|$LOGS/rocket-baseline$suffix.log")
            fi
            if live_step "After: Rocket with dot8$desc" "$LOGS/rocket$suffix.log" "ALL KERNELS MATCH" \
                "$SHOW_BENCH" "$MAKE" -C sw rocket DESIGN=dot8 ARGS="+latency=$lat +max-cycles=$MAX_CYCLES"; then
                runs+=("rocket$suffix|After: Rocket with dot8$desc|$LOGS/rocket$suffix.log")
            fi
        done
    fi
fi

# --- Chip layout (an extra) ---------------------------------------------------
# Synthesis and place and route of the coprocessor block. They need Synopsys
# Design Compiler and Cadence Innovus with licenses: set up for the
# University of Michigan servers and TSMC 16 nm (other kits: hw/pdk/). On a
# computer without them this step only says so; nothing else depends on it.

if [ "$MODE" = all ]; then
    echo
    echo "Extra: chip layout of the coprocessor (PDK: ${PDK:-tsmc16})"
    if command -v dc_shell >/dev/null 2>&1; then
        if live_step "Synthesis (Design Compiler)" "$LOGS/synth.log" \
            "dot8.syn.tcl: wrote" "$SHOW_LAYOUT" "$MAKE" -C hw synth; then
            if command -v innovus >/dev/null 2>&1; then
                live_step "Place and route (Innovus)" "$LOGS/apr.log" \
                    "^Layout:" "$SHOW_LAYOUT" "$MAKE" -C hw apr
            else
                skip "Place and route (Innovus)" "Cadence Innovus is not installed here, or there is no license for it.
    Run it on the University of Michigan servers (source hw/load_modules.bash, then make apr),
    or on any machine with Innovus and a license."
            fi
        fi
    else
        skip "Synthesis and place and route (extra)" "This computer does not have the licensed tools these need (Synopsys Design
    Compiler and Cadence Innovus). Run them on the University of Michigan servers
    (source hw/load_modules.bash, then make layout), or on any machine with the
    tools and licenses. Other process kits: hw/pdk/README.md."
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
