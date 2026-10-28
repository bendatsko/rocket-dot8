# Unit test for the dot-product coprocessor, no Rocket core needed.
#
#   make             run the testbench in Icarus Verilog
#   make verilator   run the same testbench in Verilator
#   make synth       synthesize only the functional unit (dot8_unit) with Yosys
#                    and print its gate count. This is a quick check that the
#                    design is real hardware. For area and timing, run your
#                    own synthesis tool (for example Design Compiler) on
#                    dot8_unit with a real standard-cell library.
#   make clean

SRC = Dot8RoCC.v tb/tb_dot8.v

.PHONY: test verilator synth clean

test: build/tb_icarus
	vvp -n build/tb_icarus

build/tb_icarus: $(SRC)
	mkdir -p build
	iverilog -g2012 -o $@ $(SRC)

verilator: $(SRC)
	verilator --binary --timing -Wno-fatal -Wno-lint -Wno-PINMISSING \
		--top-module tb_dot8 -Mdir build/verilator $(SRC)
	./build/verilator/Vtb_dot8

synth: Dot8RoCC.v
	yosys -q -p "read_verilog Dot8RoCC.v; synth -top dot8_unit; tee -o /dev/stdout stat"

clean:
	rm -rf build
