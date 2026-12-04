# The coprocessor on its own: tests and synthesis. No Rocket core needed.
#
#   make             run the testbench in Icarus Verilog
#   make verilator   run the same testbench in Verilator
#   make gates       gate count with no cell library (Yosys, generic gates)
#   make synth LIB=/path/to/cells.lib
#                    map the block to a standard-cell library with Yosys:
#                    area and cell counts in that library. Any Liberty file
#                    works; pdk/README.md says where to get open ones.
#   make synth-dc PDK=<name>
#                    synthesize with Synopsys Design Compiler and a process
#                    kit you describe in pdk/<name>.tcl: area, power and
#                    timing. For kits under NDA. None ships with this
#                    repository; see pdk/README.md.
#   make clean       delete the testbench builds (keeps the synthesis output)
#   make synth-clean delete the synthesis output
#
# Synthesis output goes to synth/results_<name>/, where <name> is the
# Liberty file's name (make synth) or the kit's name (make synth-dc), so
# results from different libraries never mix. It is never committed to git:
# output mapped to a kit under NDA holds that kit's data.
#
# Settings for make synth-dc, for example
#   make synth-dc PDK=mykit PDK_ROOT=/path/to/kit
#   PDK                   which kit: pdk/<PDK>.tcl
#   PDK_ROOT              where that kit is, if not where pdk/<PDK>.tcl says
#   SNPSLMD_LICENSE_FILE  Design Compiler's license server (port@host), if the
#                         tool does not already know it
#   LM_LICENSE_FILE       the same, the older way
#
# The block is dot8_block (dot8_block.v): Dot8RoCC as it sits in Rocket,
# with only the pins it uses. Rocket itself is not synthesized.

SHELL := /bin/bash

SRC = Dot8RoCC.v tb/tb_dot8.v

# synthesis settings
TOP      ?= dot8_block
SYN_SRCS  = Dot8RoCC.v dot8_block.v
LIB      ?=
PDK      ?=
PDK_ROOT ?=
export PDK_ROOT SNPSLMD_LICENSE_FILE LM_LICENSE_FILE

LIB_FILE := $(if $(LIB),$(abspath $(LIB)))
LIB_NAME := $(basename $(notdir $(LIB)))

# A computer's own tool setup for make synth-dc (for example "module load"
# lines), if it needs one: pdk/site.bash, which git ignores.
SITE_ENV = if [ -f pdk/site.bash ]; then source pdk/site.bash; fi

# Log lines that mean a license could not be checked out.
LICENSE_TROUBLE = (error|fail|unable|cannot|could not|denied).*licen[cs]e|licen[cs]e.*(error|fail|unable|denied|not available|expired)

.PHONY: test verilator gates synth synth-dc clean synth-clean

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

synth: $(SYN_SRCS)
	@if [ -z "$(LIB)" ]; then \
	  echo "make synth needs a standard-cell library (a Liberty file):"; \
	  echo "    make synth LIB=/path/to/cells.lib"; \
	  echo "hw/pdk/README.md says where to get open ones. With no library at all:"; \
	  echo "    make -C hw gates"; \
	  exit 1; \
	fi; \
	if [ ! -f "$(LIB_FILE)" ]; then echo "ERROR: no such file: $(LIB_FILE)"; exit 1; fi; \
	if ! command -v yosys >/dev/null 2>&1; then echo "ERROR: yosys is not installed. Run ./install.sh"; exit 1; fi; \
	out=synth/results_$(LIB_NAME); \
	mkdir -p $$out; \
	echo "Mapping $(TOP) to $(LIB_NAME) with Yosys (a minute or so)"; \
	yosys -q -l $$out/synth.log -p "read_verilog $(SYN_SRCS); \
	    synth -flatten -top $(TOP); \
	    dfflibmap -liberty $(LIB_FILE); \
	    abc -liberty $(LIB_FILE); \
	    opt_clean -purge; \
	    tee -o $$out/$(TOP).area.rpt stat -liberty $(LIB_FILE); \
	    write_verilog -noattr $$out/$(TOP).syn.v" >/dev/null 2>&1 \
	  || { echo "ERROR: synthesis failed. Full output: hw/$$out/synth.log"; exit 1; }; \
	grep -E "Number of cells|Chip area" $$out/$(TOP).area.rpt; \
	echo "(area in the library's own unit, um^2 in the usual open libraries)"; \
	echo "Netlist and report: hw/$$out/$(TOP).syn.v, $(TOP).area.rpt"

synth-dc:
	@if [ -z "$(PDK)" ]; then \
	  echo "make synth-dc needs a process kit: make synth-dc PDK=<name>, with hw/pdk/<name>.tcl"; \
	  echo "filled in from hw/pdk/template.tcl. See hw/pdk/README.md."; \
	  exit 1; \
	fi; \
	if [ ! -f pdk/$(PDK).tcl ]; then \
	  echo "ERROR: no settings for PDK '$(PDK)': hw/pdk/$(PDK).tcl does not exist."; \
	  echo "Copy hw/pdk/template.tcl to that name and fill it in. See hw/pdk/README.md."; \
	  exit 1; \
	fi; \
	$(SITE_ENV); \
	if ! command -v dc_shell >/dev/null 2>&1; then \
	  echo "Synopsys Design Compiler (dc_shell) is not on the PATH, so make synth-dc cannot run here."; \
	  echo "Without it: make synth LIB=/path/to/cells.lib (Yosys), or make -C hw gates."; \
	  exit 1; \
	fi; \
	mkdir -p synth/work_$(PDK) synth/results_$(PDK); \
	log=synth/results_$(PDK)/synth.log; \
	set -o pipefail; \
	( export BUILD_PDK=$(PDK); export BLOCK_TOP=$(TOP); export BLOCK_SRCS="$(SYN_SRCS)"; \
	  cd synth/work_$(PDK) && dc_shell -tcl_mode -xg_mode -f ../dot8.syn.tcl ) 2>&1 | tee $$log; \
	rc=$$?; \
	if [ $$rc != 0 ] || ! grep -q "dot8.syn.tcl: wrote" $$log; then \
	  if grep -qiE "$(LICENSE_TROUBLE)" $$log; then \
	    echo "Design Compiler could not get a license. Point it at your license server, for example:"; \
	    echo "    make synth-dc PDK=$(PDK) SNPSLMD_LICENSE_FILE=port@license-server"; \
	  fi; \
	  echo "ERROR: synthesis failed. Full output: hw/$$log"; exit 1; \
	fi; \
	echo "Netlist and reports: hw/synth/results_$(PDK)/$(TOP).syn.{v,sdc,sdf,rpt}"

clean:
	rm -rf build

synth-clean:
	rm -rf synth/work_* synth/results_*
