# rocket-dot8: run everything from here. Each folder also has its own Makefile.
#
#   make                 everything except the chip layout: all tests, all
#                        benchmarks, and the results tables (same as make all).
#                        Writes results/summary.md.
#   make check           only the tests, about a minute (setup.sh runs this)
#   make results         only the benchmarks and the results tables
#   make rocket-verilog  make rocket/generated, the Rocket Verilog of both
#                        designs, if it is missing or older than the files it
#                        is made from (setup.sh and "make" both do this too)
#   make clean           delete the builds and the benchmark results
#                        (results/summary.md, the CSVs, results/logs/). Keeps
#                        rocket/generated (minutes to remake) and the chip
#                        layout output (remade only by make layout).
#   make nuke            delete everything that is not source: all of the above,
#                        the Rocket Verilog and rocket-chip's downloads, the
#                        chip layout output, and leftovers such as LaTeX and
#                        Python temporary files. Afterwards "make" remakes
#                        everything but the layout (the first run takes about
#                        15 minutes longer, to remake the Rocket Verilog).
#   make help            print this list
#
# Chip layout of the coprocessor, not part of "make". Needs Synopsys Design
# Compiler and Cadence Innovus, with licenses, and a process kit. Set up for
# the University of Michigan servers with TSMC 16 nm, where it loads the tool
# modules itself (hw/load_modules.bash); on a computer without the tools it
# says so and stops. Other kits plug in through hw/pdk/ (see hw/pdk/README.md).
# Output goes to hw/synth/results_<PDK> and hw/apr/results_<PDK>, and is
# committed to git (the GDS opens in KLayout), except logs and Innovus's
# saved databases.
#   make synth           synthesis (Design Compiler): area, power, timing
#   make apr             place and route (Innovus): GDS and a layout picture
#   make layout          both
#   make layout-clean    delete the synthesis and layout output
#   Settings: PDK=<name> (hw/pdk/<name>.tcl, default tsmc16), PDK_ROOT=<path
#   to the kit>, and the license servers if the tools do not already know
#   them: SNPSLMD_LICENSE_FILE=port@host (Synopsys), CDS_LIC_FILE=port@host
#   (Cadence). Example: make layout PDK_ROOT=/opt/kits/CRN16FFCLL/2025.02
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
# On a computer where setup.sh could not install packages (no sudo, as on the
# University of Michigan servers), it puts the tools in ~/.rocket-dot8-tools
# instead (another folder: set ROCKET_DOT8_TOOLS), and these targets find
# them there.
#
# The work is done by tools/run_all.sh.

LATENCIES  ?= 0 40
MAX_CYCLES ?= 300000000
SPIKE      ?= $(HOME)/spike-dot8/bin/spike
export LATENCIES MAX_CYCLES SPIKE

# Tools setup.sh installed into the home folder (only where it could not
# install packages). They go first on the PATH, for the targets that use them.
ROCKET_DOT8_TOOLS ?= $(HOME)/.rocket-dot8-tools
TOOLS_PATH := $(if $(wildcard $(ROCKET_DOT8_TOOLS)/env/bin/verilator),$(ROCKET_DOT8_TOOLS)/env/bin:)

.PHONY: all check results rocket-verilog synth apr layout layout-clean clean nuke rocket-verilog-clean help list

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

synth apr layout layout-clean:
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

# Everything that is not source. The tools setup.sh installed outside this
# folder (~/spike-dot8, ~/.rocket-dot8-tools, system packages) stay.
nuke: rocket-verilog-clean layout-clean
	rm -rf tools/mnist/download
	rm -f report/*.aux report/*.log report/*.out report/*.fls report/*.fdb_latexmk
	find . -name __pycache__ -type d -prune -exec rm -rf {} +
	find . \( -name .DS_Store -o -name '*:Zone.Identifier' -o -name Thumbs.db \) -type f -delete

help list:
	@sed -n '1,/^$$/s/^# \{0,1\}//p' Makefile
