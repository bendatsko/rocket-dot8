# Build and run the benchmark.
#
#   make host            build and run on this computer, with a C model of the
#                        coprocessor (checks answers, no timing)
#   make riscv           build the RISC-V program: build/bench.elf, plus
#                        build/bench.hex for the Rocket simulation
#   make spike           build, then run it in Spike (instruction counts)
#   make rocket          build, then run it on the simulated Rocket core
#                        (real cycle counts; needs rocket/generated, see README)
#   make wave            build the small program for the waveform picture
#                        (build/wave.hex and build/wave-baseline.hex; one dot
#                        product of 64 numbers; tools/waves.py runs it)
#   make clean
#
# Add QUICK=1 to any RISC-V target to run only the small sizes, and
# DESIGN=baseline to build for the stock Rocket core (plain versions only).
# Each combination has its own file name (bench, bench-quick, bench-baseline,
# bench-baseline-quick), so they never get mixed up.
#
# The RISC-V build uses no C library (see rt/), so any RISC-V GCC works.
# The Makefile finds it by trying the usual names; to pick one yourself, use
# for example: make riscv RISCV_PREFIX=riscv64-elf-

# kernels.c comes first so the kernels sit at the same addresses in every
# build (see rt/link.ld).
SRC = kernels.c bench.c
HDR = dot8.h kernels.h

# --- RISC-V compiler -------------------------------------------------------

RISCV_PREFIXES = riscv64-unknown-elf- riscv64-elf- riscv-none-elf- \
                 riscv64-linux-gnu- riscv64-unknown-linux-gnu-
RISCV_PREFIX  ?= $(firstword $(foreach p,$(RISCV_PREFIXES),$(if $(shell command -v $(p)gcc 2>/dev/null),$(p))))

RISCV_CC      = $(RISCV_PREFIX)gcc
RISCV_OBJCOPY = $(RISCV_PREFIX)objcopy

# rv64gc with the lp64d ABI is Rocket's instruction set and every RISC-V
# GCC's default, so no special compiler build is needed.
RISCV_CFLAGS  = -march=rv64gc -mabi=lp64d -mcmodel=medany -O2 -std=gnu99 \
                -Wall -Wextra -ffreestanding -fno-common -fno-pie \
                -fno-asynchronous-unwind-tables -fno-unwind-tables -Irt
RISCV_LDFLAGS = -nostdlib -nostartfiles -static -no-pie -Wl,--build-id=none \
                -T rt/link.ld
RT = rt/crt0.S rt/rt.c rt/stdio.h rt/link.ld

# DESIGN=baseline builds for the stock Rocket core ("before"): only the plain
# version of each kernel runs. DESIGN=dot8 (the default) runs both versions.
DESIGN ?= dot8
ifeq ($(filter $(DESIGN),dot8 baseline),)
$(error DESIGN must be dot8 or baseline, not "$(DESIGN)")
endif

NAME = bench
ifeq ($(DESIGN),baseline)
RISCV_CFLAGS += -DBASELINE
NAME := $(NAME)-baseline
endif
ifeq ($(QUICK),1)
RISCV_CFLAGS += -DQUICK
NAME := $(NAME)-quick
endif

ELF = build/$(NAME).elf
HEX = build/$(NAME).hex

# --- Spike -----------------------------------------------------------------
# tools/spike-dot8/build-spike.sh installs Spike (with the coprocessor) here.
# -m gives Spike memory at 0x80000000 (the program) and at 0x60000000 (where
# tohost lives, see rt/link.ld).
# The baseline build runs on plain Spike (no --extension), which also proves
# it never uses a coprocessor instruction.
SPIKE ?= $(HOME)/spike-dot8/bin/spike
SPIKE_FLAGS = -m0x60000000:0x1000,0x80000000:0x1000000
ifeq ($(DESIGN),dot8)
SPIKE_FLAGS += --extension=dot8
endif

.PHONY: host riscv spike rocket wave check-riscv-cc clean

host: build/bench_host
	./build/bench_host

build/bench_host: $(SRC) $(HDR)
	mkdir -p build
	cc -std=gnu99 -O2 -Wall -Wextra -o $@ $(SRC)

riscv: $(ELF) $(HEX)

check-riscv-cc:
	@if [ -z "$(RISCV_PREFIX)" ]; then \
	    echo "No RISC-V compiler found (tried: $(RISCV_PREFIXES:%=%gcc))."; \
	    echo "Run ./install.sh in the top folder, or pass RISCV_PREFIX=..."; \
	    exit 1; \
	fi

$(ELF): $(SRC) $(HDR) $(RT) | check-riscv-cc
	mkdir -p build
	$(RISCV_CC) $(RISCV_CFLAGS) $(RISCV_LDFLAGS) -o $@ rt/crt0.S rt/rt.c $(SRC) -lgcc

# Memory image for the Rocket simulation: one byte per entry, addresses
# relative to 0x80000000 (Verilog $readmemh format).
$(HEX): $(ELF)
	$(RISCV_OBJCOPY) -O verilog --change-addresses=-0x80000000 $< $@

wave: build/wave.hex build/wave-baseline.hex

build/wave.elf: wave.c kernels.c $(HDR) $(RT) | check-riscv-cc
	mkdir -p build
	$(RISCV_CC) $(filter-out -DBASELINE,$(RISCV_CFLAGS)) $(RISCV_LDFLAGS) -o $@ rt/crt0.S rt/rt.c kernels.c wave.c -lgcc

build/wave-baseline.elf: wave.c kernels.c $(HDR) $(RT) | check-riscv-cc
	mkdir -p build
	$(RISCV_CC) $(filter-out -DBASELINE,$(RISCV_CFLAGS)) -DBASELINE $(RISCV_LDFLAGS) -o $@ rt/crt0.S rt/rt.c kernels.c wave.c -lgcc

build/wave.hex build/wave-baseline.hex: build/%.hex: build/%.elf
	$(RISCV_OBJCOPY) -O verilog --change-addresses=-0x80000000 $< $@

spike: $(ELF)
	@if [ ! -x "$(SPIKE)" ]; then \
	    echo "Spike with the coprocessor is not installed at $(SPIKE)."; \
	    echo "Install it with: ./install.sh (in the top folder)"; \
	    exit 1; \
	fi
	$(SPIKE) $(SPIKE_FLAGS) $(ELF)

rocket: $(HEX)
	$(MAKE) -C ../rocket run DESIGN=$(DESIGN) PROGRAM=$(abspath $(HEX))

clean:
	rm -rf build
