LLVM_CONFIG ?= $(shell command -v llvm-config 2>/dev/null || test ! -x /opt/homebrew/opt/llvm/bin/llvm-config || printf '%s' /opt/homebrew/opt/llvm/bin/llvm-config)
LLVM_BIN = $(shell $(LLVM_CONFIG) --bindir 2>/dev/null)
CLANG ?= $(LLVM_BIN)/clang
CLANGXX ?= $(LLVM_BIN)/clang++
OPT ?= $(LLVM_BIN)/opt
PYTHON ?= python3
HOST_CC ?= cc
RISCV_PREFIX ?= $(firstword $(foreach p,riscv64-unknown-elf- riscv64-elf- riscv64-none-elf- riscv64-linux-gnu-,$(if $(shell command -v $(p)gcc 2>/dev/null),$(p))))
RISCV_CC = $(RISCV_PREFIX)gcc
RISCV_OBJCOPY = $(RISCV_PREFIX)objcopy
SPIKE ?= $(HOME)/spike-dot8/bin/spike
ROCKET ?= ../rocket/build/dot8/rocket-sim
LATENCIES ?= 0 20 40 80
BUILD = build
BENCH_OUT ?= $(BUILD)/benchmarks
PLUGIN = $(BUILD)/Dot8Pass.so
SW = ../sw
RT = $(SW)/rt
RV64 = -march=rv64gc -mabi=lp64d -mcmodel=medany
FLAGS = -O2 -ffreestanding -ffunction-sections -fdata-sections -I$(SW) -I$(RT)
DOT8CC = $(PYTHON) dot8cc.py --clang "$(CLANG)" --opt "$(OPT)" --plugin "$(PLUGIN)" -I$(SW) -I$(RT)
AUTO = $(DOT8CC) --enable-dot8
AUTO_SUPPORT = dot8_dispatch.c dot8_packed.h dot8_intrinsics.h
KERNELS = dot gemv gemm conv3x3 fir mlp_layer1 mlp_layer2 mlp
# Both builds include the source's handwritten functions. Rename the copies
# in the automatic build so the linker can discard their unused sections.
RENAME = $(foreach name,$(KERNELS),-D$(name)_base=$(name)_auto -D$(name)_dot8=$(name)_unused_dot8)

.PHONY: all runtime check test-ir test-host test-spike test-rocket bench clean check-llvm check-linker
all: $(PLUGIN)

runtime: $(BUILD)/dot8_runtime.o

check-llvm:
	@test -n "$(LLVM_CONFIG)" && test -x "$(CLANG)" && test -x "$(OPT)" || { echo 'Set LLVM_CONFIG to llvm-config from an LLVM installation with clang and opt.'; exit 1; }

check-linker:
	@test -n "$(RISCV_PREFIX)" || { echo 'Install a RISC-V GCC toolchain or set RISCV_PREFIX.'; exit 1; }

$(BUILD):
	mkdir -p $@

$(PLUGIN): Dot8Pass.cpp LowerIntrinsics.h RecognizeDot.h | $(BUILD) check-llvm
	$(CLANGXX) -std=c++17 -O2 -fPIC -shared $$($(LLVM_CONFIG) --cxxflags) $< -o $@ $$($(LLVM_CONFIG) --ldflags --link-shared --libs --system-libs)

$(BUILD)/scalar.o: $(SW)/kernels.c $(SW)/dot8.h $(SW)/kernels.h dot8cc.py | $(BUILD) check-llvm
	$(DOT8CC) $< -o $@

$(BUILD)/auto.o: $(SW)/kernels.c $(SW)/dot8.h $(SW)/kernels.h dot8cc.py $(AUTO_SUPPORT) $(PLUGIN) Makefile
	$(AUTO) $(RENAME) $< -o $@

$(BUILD)/dot8_runtime.o: dot8_runtime.c dot8cc.py $(AUTO_SUPPORT) $(PLUGIN)
	$(AUTO) $< -o $@

$(BUILD)/crt0.o: $(RT)/crt0.S | $(BUILD) check-linker
	$(RISCV_CC) $(RV64) -c $< -o $@

$(BUILD)/rt.o: $(RT)/rt.c $(RT)/stdio.h | $(BUILD) check-linker
	$(RISCV_CC) $(RV64) $(FLAGS) -c $< -o $@

$(BUILD)/bench.o: bench.c $(SW)/kernels.h $(SW)/mnist_net.h | $(BUILD) check-llvm
	$(CLANG) --target=riscv64-unknown-elf $(RV64) $(FLAGS) -Wall -Wextra -Werror -c $< -o $@

$(BUILD)/test.o: test.c | $(BUILD) check-llvm
	$(CLANG) --target=riscv64-unknown-elf $(RV64) $(FLAGS) -Wall -Wextra -Werror -c $< -o $@

$(BUILD)/patterns.o: patterns.c dot8cc.py $(AUTO_SUPPORT) $(PLUGIN)
	$(AUTO) $< -o $@

$(BUILD)/patterns.ll: patterns.c dot8cc.py $(AUTO_SUPPORT) $(PLUGIN)
	$(AUTO) --emit ir $< -o $@

$(BUILD)/patterns-scalar.ll: patterns.c dot8_intrinsics.h dot8cc.py | $(BUILD) check-llvm
	$(DOT8CC) --emit ir $< -o $@

$(BUILD)/runtime.s: dot8_runtime.c dot8cc.py $(AUTO_SUPPORT) $(PLUGIN)
	$(AUTO) --emit assembly $< -o $@

$(BUILD)/auto.ll: $(SW)/kernels.c $(SW)/dot8.h $(SW)/kernels.h dot8cc.py $(AUTO_SUPPORT) $(PLUGIN) Makefile
	$(AUTO) $(RENAME) --emit ir $< -o $@

$(BUILD)/bench.elf: $(addprefix $(BUILD)/,crt0.o rt.o bench.o scalar.o auto.o dot8_runtime.o) $(RT)/link.ld
	$(RISCV_CC) $(RV64) -nostdlib -static -no-pie -Wl,--build-id=none,--gc-sections -T $(RT)/link.ld -o $@ $(filter %.o,$^) -lgcc

$(BUILD)/test.elf: $(addprefix $(BUILD)/,crt0.o rt.o test.o patterns.o dot8_runtime.o) $(RT)/link.ld
	$(RISCV_CC) $(RV64) -nostdlib -static -no-pie -Wl,--build-id=none,--gc-sections -T $(RT)/link.ld -o $@ $(filter %.o,$^) -lgcc

$(BUILD)/%.hex: $(BUILD)/%.elf
	$(RISCV_OBJCOPY) -O verilog --change-addresses=-0x80000000 $< $@

$(BUILD)/test_runtime_host: dot8_runtime.c test_runtime.c dot8_intrinsics.h dot8_packed.h | $(BUILD)
	$(HOST_CC) -std=c11 -O2 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-sanitize-recover=all $(filter %.c,$^) -o $@

test-ir: $(BUILD)/patterns.ll $(BUILD)/patterns-scalar.ll $(BUILD)/runtime.s $(BUILD)/auto.ll
	$(PYTHON) check_codegen.py $(BUILD)

test-host: $(BUILD)/test_runtime_host
	$<

test-spike: $(BUILD)/test.elf
	$(SPIKE) --extension=dot8 -m0x60000000:0x1000,0x80000000:0x1000000 $<

test-rocket: $(BUILD)/test.hex
	$(ROCKET) +program=$(abspath $<) +max-cycles=100000000

check: test-ir test-host test-spike test-rocket

bench: $(BUILD)/bench.elf $(BUILD)/bench.hex
	$(PYTHON) benchmark.py --elf $(BUILD)/bench.elf --hex $(BUILD)/bench.hex --spike "$(SPIKE)" --rocket "$(ROCKET)" --latencies $(LATENCIES) --out "$(BENCH_OUT)"

clean:
	rm -rf build
