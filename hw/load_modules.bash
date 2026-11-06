#!/bin/bash
# load_modules.bash - put Design Compiler and Innovus on the PATH, on the
# University of Michigan EECS servers that have the TSMC 16 nm kit.
#
#   source hw/load_modules.bash
#   make layout
#
# Same tool versions as Ben's supervisor flow (load_modules.bash there).
# If a module fails to load, run eecstokens and aklog first.
# Elsewhere, put dc_shell and innovus on the PATH your own way and see
# hw/pdk/README.md for the kit and license settings.

if ! command -v module >/dev/null 2>&1; then
    echo "load_modules.bash: there is no 'module' command here. This script is for the"
    echo "University of Michigan servers. Elsewhere, see hw/pdk/README.md."
    return 1 2>/dev/null || exit 1
fi

module unload innovus 2>/dev/null
# Innovus 21.14: the version every supervisor APR run used.
module load innovus/21.14.000
module load synopsys-synth/2023.12-SP5
module load calibre/2025.2_14.11_aok
