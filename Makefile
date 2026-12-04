# rocket-dot8: run everything from here. Each folder also has its own Makefile.
#
#   make                 all tests, all benchmarks, and the results tables
#                        (same as make all). Writes results/summary.md.
#   make check           only the tests, about a minute
#   make results         only the benchmarks and the results tables
#   make rocket-verilog  make rocket/generated, the Rocket Verilog of both
#                        designs, if it is missing or older than the files it
#                        is made from ("make" does this too)
#   make clean           delete the builds and the benchmark results
#                        (results/summary.md, the CSVs, results/logs/). Keeps
#                        rocket/generated (minutes to remake) and the
#                        synthesis output (remade only by make synth).
#   make nuke            delete everything that is not source: all of the above,
#                        the Rocket Verilog and rocket-chip's downloads, the
#                        synthesis output, and Python temporary files.
#                        Afterwards "make" remakes everything but the
#                        synthesis (the first run takes about 15 minutes
#                        longer, to remake the Rocket Verilog).
#   make help            print this list
#
# Synthesis of the coprocessor block, not part of "make" (see hw/pdk/README.md).
# No cell library or process kit ships with this repository.
#   make synth LIB=/path/to/cells.lib
#                        map the block to any standard-cell library (a Liberty
#                        file) with Yosys: area and cell counts
#   make synth-dc PDK=<name>
#                        synthesize with Synopsys Design Compiler and a kit
#                        you describe in hw/pdk/<name>.tcl: area, power, timing
#   make synth-clean     delete the synthesis output
#   With no library at all: make -C hw gates (generic gates)
#
# Settings, for example: make LATENCIES="0 20 80"
#   LATENCIES    extra memory delay, in cycles, for each Rocket run (default 0 40)
#   MAX_CYCLES   give up a Rocket run after this many cycles (default 300 million)
#   SPIKE        where Spike is (default ~/spike-dot8/bin/spike)
#
# What LATENCIES means: on top of the time the simulated memory always takes,
# every memory request waits this many more cycles before its data comes
# back. 0 is the best case for both cores. 40 makes every cache miss about
# 40 cycles longer, roughly the step from an on-chip cache to main memory.
# Everything else that sets the timing is fixed by the design, not by a
# setting: see "What sets the timing" in README.md.
#
# On a computer where install.sh could not install packages (no sudo, as on a
# shared server), it puts the tools in ~/.rocket-dot8-tools instead (another
# folder: set ROCKET_DOT8_TOOLS), and these targets find them there.
#
# The work is done by tools/run_all.sh.

LATENCIES  ?= 0 40
MAX_CYCLES ?= 300000000
SPIKE      ?= $(HOME)/spike-dot8/bin/spike
export LATENCIES MAX_CYCLES SPIKE

# Tools install.sh installed into the home folder (only where it could not
# install packages). They go first on the PATH, for the targets that use them.
ROCKET_DOT8_TOOLS ?= $(HOME)/.rocket-dot8-tools
TOOLS_PATH := $(if $(wildcard $(ROCKET_DOT8_TOOLS)/env/bin/verilator),$(ROCKET_DOT8_TOOLS)/env/bin:)

.PHONY: all check results rocket-verilog synth synth-dc synth-clean clean nuke rocket-verilog-clean help list

all:
	@PATH="$(TOOLS_PATH)$$PATH" bash tools/run_all.sh

check:
	@PATH="$(TOOLS_PATH)$$PATH" bash tools/run_all.sh --tests

results:
	@PATH="$(TOOLS_PATH)$$PATH" bash tools/run_all.sh --results

# rocket/generated is made on each computer (it is not in git), and made
# again when any of these files is newer than it.
ROCKET_SOURCES = hw/Dot8RoCC.v rocket/Dot8Config.scala rocket/generate.sh rocket/make_wrapper.py

rocket-verilog:
	@stale=0; \
	for d in baseline dot8; do \
	    t=rocket/generated/$$d/RocketTop.sv; \
	    if [ ! -f $$t ]; then stale=1; continue; fi; \
	    for f in $(ROCKET_SOURCES); do \
	        if [ $$f -nt $$t ]; then stale=1; fi; \
	    done; \
	done; \
	if [ $$stale = 1 ]; then \
	    PATH="$(TOOLS_PATH)$$PATH" bash rocket/generate.sh; \
	else \
	    echo "rocket/generated is up to date."; \
	fi

# LIB may be given relative to this folder.
synth:
	@PATH="$(TOOLS_PATH)$$PATH" $(MAKE) --no-print-directory -C hw synth LIB="$(if $(LIB),$(abspath $(LIB)))"

synth-dc synth-clean:
	@$(MAKE) --no-print-directory -C hw $@

clean:
	$(MAKE) -C hw clean
	$(MAKE) -C sw clean
	$(MAKE) -C rocket clean
	rm -rf results/logs results/summary.md results/*.csv

# Also delete the Rocket Verilog (rocket/generated) and rocket-chip's
# downloads (rocket/.work); the next make remakes them (about 15 minutes).
rocket-verilog-clean: clean
	find rocket/generated -mindepth 1 ! -name README.md -exec rm -rf {} +
	rm -rf rocket/.work

# Everything that is not source. The tools install.sh installed outside this
# folder (~/spike-dot8, ~/.rocket-dot8-tools, system packages) stay: that
# is ./uninstall.sh.
nuke: rocket-verilog-clean synth-clean
	rm -rf tools/mnist/download
	find . -name __pycache__ -type d -prune -exec rm -rf {} +
	find . \( -name .DS_Store -o -name '*:Zone.Identifier' -o -name Thumbs.db \) -type f -delete

help list:
	@sed -n '1,/^$$/s/^# \{0,1\}//p' Makefile
