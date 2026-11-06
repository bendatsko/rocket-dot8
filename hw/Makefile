# The coprocessor on its own: tests, synthesis and layout. No Rocket core
# needed.
#
#   make             run the testbench in Icarus Verilog
#   make verilator   run the same testbench in Verilator
#   make gates       quick gate count of the coprocessor block with Yosys
#                    (generic gates, no real cell library; runs anywhere)
#
# Synthesis and layout need Synopsys Design Compiler and Cadence Innovus,
# with licenses, and a process kit (PDK). They are set up for the University
# of Michigan EECS servers with TSMC 16 nm; there they load the tool modules
# themselves (load_modules.bash) when dc_shell or innovus is not on the PATH
# yet. Other kits plug in through pdk/ (see pdk/README.md):
#
#   make synth       synthesize the coprocessor block (Design Compiler):
#                    netlist, area, power and timing in synth/results_<PDK>/
#   make apr         place and route it (Innovus): GDS, reports and a picture
#                    of the layout in apr/results_<PDK>/dot8_block/
#   make layout      both, one after the other
#   make clean       delete the testbench builds (keeps the layout output)
#   make layout-clean  delete the synthesis and layout output too
#
# Settings for synthesis and layout, for example
#   make layout PDK=mykit PDK_ROOT=/path/to/kit
#   PDK                   which kit: pdk/<PDK>.tcl (default tsmc16)
#   PDK_ROOT              where that kit is, if not where pdk/<PDK>.tcl says
#   SNPSLMD_LICENSE_FILE  Design Compiler's license server (port@host), if the
#                         tools do not already know it
#   CDS_LIC_FILE          Innovus's license server (port@host), likewise
#   LM_LICENSE_FILE       license servers for both, the older way
#   BLOCK_ASPECT          die width:height for place and route (default 1)
#
# The block is dot8_block (dot8_block.v): Dot8RoCC as it sits in Rocket,
# with only the pins it uses. Rocket itself is not synthesized.

SHELL := /bin/bash

SRC = Dot8RoCC.v tb/tb_dot8.v

# synthesis and layout settings
PDK               ?= tsmc16
PDK_ROOT          ?=
TOP               ?= dot8_block
SYN_SRCS          = Dot8RoCC.v dot8_block.v
BLOCK_ASPECT      ?=
APR_TIMEOUT_HOURS ?= 12
export PDK_ROOT SNPSLMD_LICENSE_FILE CDS_LIC_FILE LM_LICENSE_FILE

# Ali's APR driver (from Ben's supervisor flow), in apr/generic_flow/. If a
# file of it is ever missing, it is copied from the supervisor checkout
# on the University of Michigan servers, when that is reachable
# (see apr/generic_flow/README.md).
GENERIC_FLOW_FILES = utils.tcl validate_import_netlist.tcl classes.tcl APRDriver.tcl
SUPERVISOR_FLOW ?= /afs/eecs.umich.edu/analog/users/bdatsko/TSMCN16FFC/libraries/cerberus_supervisor_rtl/apr/generic_flow

# On the University of Michigan servers: load the tool modules when the tool
# is not on the PATH yet. Nothing happens elsewhere.
LOAD_MODULES = if ! command -v $(1) >/dev/null 2>&1 && [ -f load_modules.bash ]; then \
	  source load_modules.bash >/dev/null 2>&1 || true; \
	fi

# What to say on a computer without the tools.
define NO_TOOL
	echo "$(1) is not installed on this computer, or this computer has no license for it."; \
	echo "$(2) needs $(1) with a license, so it cannot run here."; \
	echo "Run it on the University of Michigan servers (make $(3) loads the tools there; if it"; \
	echo "still says this there, run eecstokens and aklog, then try again),"; \
	echo "or on any machine that has $(1) and a license. Other process kits: see hw/pdk/README.md."; \
	echo "Everything else in this project (tests, benchmarks, results) runs here: make"
endef

# Log lines that mean a license could not be checked out.
LICENSE_TROUBLE = (error|fail|unable|cannot|could not|denied).*licen[cs]e|licen[cs]e.*(error|fail|unable|denied|not available|expired)

# What to say when the tool started but could not get a license.
define NO_LICENSE
	echo "$(1) could not get a license. Point it at your license server, for example:"; \
	echo "    make $(3) $(2)=port@license-server"; \
	echo "(On the University of Michigan servers, the tool modules set this up; if a module did"; \
	echo "not load, run eecstokens and aklog, then try again.)"
endef

.PHONY: test verilator gates synth apr layout clean layout-clean check-pdk

test: build/tb_icarus
	vvp -n build/tb_icarus

build/tb_icarus: $(SRC)
	mkdir -p build
	iverilog -g2012 -o $@ $(SRC)

verilator: $(SRC)
	verilator --binary --timing -Wno-fatal -Wno-lint -Wno-PINMISSING \
		--top-module tb_dot8 -Mdir build/verilator $(SRC)
	./build/verilator/Vtb_dot8

gates: $(SYN_SRCS)
	yosys -q -p "read_verilog $(SYN_SRCS); synth -flatten -top $(TOP); tee -o /dev/stdout stat"

check-pdk:
	@test -f pdk/$(PDK).tcl || { \
	  echo "ERROR: no settings for PDK '$(PDK)': hw/pdk/$(PDK).tcl does not exist."; \
	  echo "Kits set up: $$(cd pdk && ls *.tcl | sed 's/\.tcl$$//' | grep -v '^template$$' | tr '\n' ' ')"; \
	  echo "To add one, see hw/pdk/README.md."; exit 1; }

synth: check-pdk
	@$(call LOAD_MODULES,dc_shell); \
	if ! command -v dc_shell >/dev/null 2>&1; then \
	  $(call NO_TOOL,Synopsys Design Compiler (dc_shell),Synthesis,synth); \
	  exit 0; \
	fi; \
	mkdir -p synth/work_$(PDK) synth/results_$(PDK); \
	log=synth/results_$(PDK)/synth.log; \
	set -o pipefail; \
	( export BUILD_PDK=$(PDK); export BLOCK_TOP=$(TOP); export BLOCK_SRCS="$(SYN_SRCS)"; \
	  cd synth/work_$(PDK) && dc_shell -tcl_mode -xg_mode -f ../dot8.syn.tcl ) 2>&1 | tee $$log; \
	rc=$$?; \
	if [ $$rc != 0 ] || ! grep -q "dot8.syn.tcl: wrote" $$log; then \
	  if grep -qiE "$(LICENSE_TROUBLE)" $$log; then $(call NO_LICENSE,Design Compiler,SNPSLMD_LICENSE_FILE,synth); fi; \
	  echo "ERROR: synthesis failed. Full output: hw/$$log"; exit 1; \
	fi; \
	echo "Netlist and reports: hw/synth/results_$(PDK)/$(TOP).syn.{v,sdc,sdf,rpt}"

apr: check-pdk
	@$(call LOAD_MODULES,innovus); \
	if ! command -v innovus >/dev/null 2>&1; then \
	  $(call NO_TOOL,Cadence Innovus (innovus),Place and route,apr); \
	  exit 0; \
	fi; \
	test -f synth/results_$(PDK)/$(TOP).syn.v || { echo "ERROR: no netlist for PDK $(PDK) yet. Run make synth first."; exit 1; }; \
	for f in $(GENERIC_FLOW_FILES); do \
	  if [ ! -f apr/generic_flow/$$f ] && [ -f "$(SUPERVISOR_FLOW)/$$f" ]; then \
	    cp "$(SUPERVISOR_FLOW)/$$f" apr/generic_flow/$$f && \
	    echo "Copied hw/apr/generic_flow/$$f from $(SUPERVISOR_FLOW). Commit it: git add hw/apr/generic_flow/$$f"; \
	  fi; \
	  test -f apr/generic_flow/$$f || { \
	    echo "ERROR: hw/apr/generic_flow/$$f is missing, and $(SUPERVISOR_FLOW) does not have it."; \
	    echo "Copy it from the apr/generic_flow/ folder of the supervisor checkout:"; \
	    echo "    cp <supervisor checkout>/apr/generic_flow/$$f hw/apr/generic_flow/"; \
	    echo "or point make at that folder: make apr SUPERVISOR_FLOW=<supervisor checkout>/apr/generic_flow"; exit 1; }; \
	done; \
	mkdir -p apr/work_$(PDK) apr/results_$(PDK); \
	log=apr/results_$(PDK)/apr.log; \
	set -o pipefail; \
	( export BUILD_PDK=$(PDK); export BLOCK_TOP=$(TOP); export BLOCK_ASPECT="$(BLOCK_ASPECT)"; \
	  cd apr/work_$(PDK) && timeout '$(APR_TIMEOUT_HOURS)h' innovus -init ../dot8.apr.tcl < /dev/null ) 2>&1 | tee $$log; \
	rc=$$?; \
	if [ $$rc != 0 ] || [ ! -f apr/results_$(PDK)/$(TOP)/APR_CHECKS_PASSED ]; then \
	  if grep -qiE "$(LICENSE_TROUBLE)" $$log; then $(call NO_LICENSE,Innovus,CDS_LIC_FILE,apr); fi; \
	  echo "ERROR: place and route did not finish cleanly. Full output: hw/$$log"; exit 1; \
	fi; \
	echo "Layout:   hw/apr/results_$(PDK)/$(TOP)/$(TOP).gds"; \
	echo "Picture:  hw/apr/results_$(PDK)/$(TOP)/$(TOP).layout.gif (made only when run with a display)"; \
	echo "Reports:  hw/apr/results_$(PDK)/$(TOP)/reports/"

layout:
	@$(MAKE) --no-print-directory synth
	@$(call LOAD_MODULES,dc_shell); \
	if command -v dc_shell >/dev/null 2>&1; then $(MAKE) --no-print-directory apr; fi

clean:
	rm -rf build

layout-clean:
	rm -rf synth/work_* synth/results_* apr/work_* apr/results_* apr/generic_flow/mmmc_view*
