# rocket-dot8: run everything from here. Each folder also has its own Makefile.
#
#   make                 everything: all tests, all benchmarks, and the results
#                        tables (same as make all). Writes results/summary.md.
#   make check           only the tests, about a minute (setup.sh runs this)
#   make results         only the benchmarks and the results tables
#   make rocket-verilog  make rocket/generated, the Rocket Verilog of both
#                        designs, if it is missing or older than the files it
#                        is made from (setup.sh and "make" both do this too)
#   make clean           delete build files (keeps results/)
#   make help            print this list
#
# Settings, for example: make LATENCIES="0 20 80"
#   LATENCIES    extra memory delay, in cycles, for each Rocket run (default 0 40)
#   MAX_CYCLES   give up a Rocket run after this many cycles (default 300 million)
#   SPIKE        where Spike is (default ~/spike-dot8/bin/spike)
#
# The work is done by tools/run_all.sh.

LATENCIES  ?= 0 40
MAX_CYCLES ?= 300000000
SPIKE      ?= $(HOME)/spike-dot8/bin/spike
export LATENCIES MAX_CYCLES SPIKE

.PHONY: all check results rocket-verilog clean help list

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

clean:
	$(MAKE) -C hw clean
	$(MAKE) -C sw clean
	$(MAKE) -C rocket clean

help list:
	@sed -n '1,/^$$/s/^# \{0,1\}//p' Makefile
