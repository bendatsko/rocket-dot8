# rocket-dot8: run everything from here. Each folder also has its own Makefile.
#
#   make                 everything: all tests, all benchmarks, and the results
#                        tables (same as make all). Writes results/summary.md.
#                        Where Design Compiler and Innovus are installed and
#                        licensed it also does the chip layout below;
#                        elsewhere it says it skipped it.
#   make check           only the tests, about a minute (setup.sh runs this)
#   make results         only the benchmarks and the results tables
#   make rocket-verilog  make rocket/generated, the Rocket Verilog of both
#                        designs, if it is missing or older than the files it
#                        is made from (setup.sh and "make" both do this too)
#   make clean           delete everything make made: build files, the results
#                        (results/summary.md, the CSVs, results/logs/), and
#                        synthesis and layout output. Keeps rocket/generated,
#                        the Rocket Verilog, which takes minutes to remake
#                        (make rocket-verilog-clean deletes that too).
#   make help            print this list
#
# Chip layout of the coprocessor. Needs Synopsys Design Compiler and Cadence
# Innovus, with licenses, and a process kit. Set up for the University of
# Michigan servers with TSMC 16 nm (first: source hw/load_modules.bash); on
# a computer without the tools it says so and stops. Other kits plug in
# through hw/pdk/ (see hw/pdk/README.md). Output goes to hw/synth/results_<PDK>
# and hw/apr/results_<PDK>, and is never committed.
#   make synth           synthesis (Design Compiler): area, power, timing
#   make apr             place and route (Innovus): GDS and a layout picture
#   make layout          both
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
# The work is done by tools/run_all.sh.

LATENCIES  ?= 0 40
MAX_CYCLES ?= 300000000
SPIKE      ?= $(HOME)/spike-dot8/bin/spike
export LATENCIES MAX_CYCLES SPIKE

.PHONY: all check results rocket-verilog synth apr layout clean rocket-verilog-clean help list

all:
	@bash tools/run_all.sh

check:
	@bash tools/run_all.sh --tests

results:
	@bash tools/run_all.sh --results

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
	    bash rocket/generate.sh; \
	else \
	    echo "rocket/generated is up to date."; \
	fi

synth apr layout:
	@$(MAKE) --no-print-directory -C hw $@

clean:
	$(MAKE) -C hw clean
	$(MAKE) -C sw clean
	$(MAKE) -C rocket clean
	rm -rf results/logs results/summary.md results/*.csv
	rm -rf hw/synth/work_* hw/synth/results_* hw/apr/work_* hw/apr/results_*

# Also delete the Rocket Verilog (rocket/generated) and rocket-chip's
# downloads (rocket/.work); the next make remakes them (about 15 minutes).
rocket-verilog-clean: clean
	find rocket/generated -mindepth 1 ! -name README.md -exec rm -rf {} +
	rm -rf rocket/.work

help list:
	@sed -n '1,/^$$/s/^# \{0,1\}//p' Makefile
