# The Rocket core, simulated in Verilator. There are two designs (see
# Dot8Config.scala), picked with DESIGN=:
#   DESIGN=dot8       "after": Rocket with the dot8 coprocessor (the default)
#   DESIGN=baseline   "before": the stock Rocket core
#
#   make sim                      build the simulator (build/<design>/rocket-sim).
#                                 The first build takes several minutes.
#   make run PROGRAM=<file.hex>   build if needed, then run a program.
#                                 Easier: "make rocket" in sw/.
#   make test                     check the harness (memory and console) with
#                                 a stand-in core. Needs no generated files.
#   make clean
#
# Options:
#   ARGS="+latency=40"            extra memory delay, in cycles
#   ARGS="+max-cycles=1000000"    give up after this many cycles
#   TRACE=1                       build with waveform recording (into
#                                 build/<design>-waves/, so the normal
#                                 simulator stays), then run with
#                                 ARGS=+waves=out.fst (open it in GTKWave)
#
# The Rocket Verilog in generated/<design>/ comes from generate.sh, which
# the top-level "make" runs (see the README).

DESIGN  ?= dot8
ifeq ($(filter $(DESIGN),dot8 baseline),)
$(error DESIGN must be dot8 or baseline, not "$(DESIGN)")
endif

GEN      = generated/$(DESIGN)
GEN_SRC  = $(sort $(wildcard $(GEN)/*.sv $(GEN)/*.v))
HARNESS  = harness/axi_mem.v harness/axi_tohost.v harness/tb_rocket.v
MAIN     = $(CURDIR)/harness/sim_main.cpp
ifeq ($(TRACE),1)
BUILD    = build/$(DESIGN)-waves
else
BUILD    = build/$(DESIGN)
endif
SIM      = $(BUILD)/rocket-sim
ifeq ($(DESIGN),baseline)
PROGRAM ?= ../sw/build/bench-baseline.hex
else
PROGRAM ?= ../sw/build/bench.hex
endif
VERILATOR ?= verilator

# Most of these match what Chipyard passes to Verilator for the same Rocket
# and firtool versions. PRINTF_COND=0 silences Rocket's debug printouts.
# --assert turns on the design's built-in checks: a failed one stops the
# simulation with a message naming the Verilog file and line.
#
# One difference from Chipyard: every register and memory starts at 0
# (--x-initial 0, --x-assign 0, and no RANDOMIZE_* defines). With random
# start values, each design draws its own random numbers, and the design
# with the coprocessor has more registers, so the parts both cores share
# (branch predictor, caches) would start in different states. Starting at 0,
# the stock core and the core with dot8 run the plain code cycle for cycle
# the same, which the results check (see tools/summarize.py).
VFLAGS = --cc --exe --build -j 0 --top-module tb_rocket \
         -O3 --x-assign 0 --x-initial 0 \
         --output-split 10000 --output-split-cfuncs 100 \
         --assert -Wno-fatal -Wno-lint -Wno-style \
         --timescale 1ns/1ps --max-num-width 1048576 \
         +define+PRINTF_COND=0

# Waveforms (FST). Verilator's FST writer needs the zlib and LZ4 headers and
# libraries. With the tools ./install.sh puts in the home folder, they sit
# next to verilator, where the compiler does not look by itself.
ifeq ($(TRACE),1)
VPREFIX := $(abspath $(dir $(shell command -v $(VERILATOR)))..)
VFLAGS += --trace-fst -CFLAGS -I$(VPREFIX)/include \
          -LDFLAGS "-L$(VPREFIX)/lib -Wl,-rpath,$(VPREFIX)/lib -llz4 -lz"
endif

.PHONY: sim run test clean

sim: $(SIM)

$(SIM): $(GEN_SRC) $(HARNESS) $(MAIN) Makefile
	@if [ ! -f $(GEN)/RocketTop.sv ]; then \
	    echo "rocket/$(GEN)/RocketTop.sv is missing."; \
	    echo "The Rocket Verilog has not been made yet. Make it with: make rocket-verilog (in the top folder)"; \
	    exit 1; \
	fi
	mkdir -p $(BUILD)
	$(VERILATOR) $(VFLAGS) -Mdir $(BUILD)/obj -o ../rocket-sim $(GEN_SRC) $(HARNESS) $(MAIN)

run: $(SIM)
	@if [ ! -f "$(PROGRAM)" ]; then \
	    echo "$(PROGRAM) not found. Build it first: cd ../sw && make riscv DESIGN=$(DESIGN)"; \
	    exit 1; \
	fi
	$(SIM) +program=$(PROGRAM) $(ARGS)

# The stand-in core (harness/test/fake_rocket.v) exits with code 42 and prints
# "harness ok" when every check passes. Run once without and once with extra
# memory delay.
test:
	mkdir -p build
	$(VERILATOR) --cc --exe --build -j 0 --timing --top-module tb_rocket \
	    -Wno-fatal -Wno-lint -Wno-style -Mdir build/test -o harness-test \
	    harness/test/fake_rocket.v $(HARNESS) $(MAIN)
	@for lat in 0 7; do \
	    ./build/test/harness-test +program=harness/test/test.hex +latency=$$lat > build/test/out.txt 2>&1; \
	    code=$$?; cat build/test/out.txt; \
	    if [ $$code -ne 42 ] || ! grep -q "harness ok" build/test/out.txt; then \
	        echo "HARNESS TEST FAILED (latency $$lat, exit code $$code)"; exit 1; \
	    fi; \
	done
	@echo "HARNESS TEST PASSED"

clean:
	rm -rf build
