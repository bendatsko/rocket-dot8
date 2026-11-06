#!/usr/bin/env bash
# Builds Spike, the standard RISC-V instruction simulator, with the dot8
# coprocessor model built in. Spike runs programs in seconds and checks their
# answers, but it does not model real timing.
#
#   ./tools/spike-dot8/build-spike.sh       installs to ~/spike-dot8
#   cd sw && make spike                      runs the benchmark in it
#
# Needs git, a C++ compiler, make, and the device tree compiler (dtc).
# install.sh installs those and then runs this script.
#
# Current Spike cannot load extensions from a separate library (it crashes with
# 'Plugin "imsic_mmio" already registered'), so the model is compiled into
# Spike's own source instead.

set -euo pipefail

PREFIX="${1:-$HOME/spike-dot8}"
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$PREFIX/src"
SPIKE_COMMIT=d84c18386ecbaf106cc6b95b0c7db99556c69098   # the Spike version this was tested with

rm -rf "$SRC"
git clone https://github.com/riscv-software-src/riscv-isa-sim.git "$SRC"
cd "$SRC"
git checkout "$SPIKE_COMMIT"
git submodule update --init

cp "$HERE/dot8.cc" riscv/dot8.cc
printf '\n// rocket-dot8: build the dot8 coprocessor model into Spike itself\n#include "dot8.cc"\n' >> riscv/extensions.cc

mkdir -p build
cd build
../configure --prefix="$PREFIX"
make -j"$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)"
make install

echo "Done. Spike is in $PREFIX/bin. To run the benchmark: cd sw && make spike"
