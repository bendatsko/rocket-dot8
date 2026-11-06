#!/bin/bash
# load_modules.bash - put Design Compiler, Innovus and Calibre on the PATH,
# on the University of Michigan EECS servers that have the TSMC 16 nm kit.
#
#   source hw/load_modules.bash
#
# You rarely need to run this yourself: setup.sh sources it, and
# "make synth", "make apr" and "make layout" source it on their own when
# dc_shell or innovus is not on the PATH yet.
#
# Same tool versions as Ben's supervisor flow (load_modules.bash there).
# If a module fails to load, run eecstokens and aklog first.
# Elsewhere, put dc_shell and innovus on the PATH your own way and see
# hw/pdk/README.md for the kit and license settings.

# A shell started by make (or any script) may not have the "module" command
# yet, even on a server that has modules: it is set up by the login shell.
# In that case, set it up here from the modules system's own start-up file.
if ! type module >/dev/null 2>&1; then
    for f in "${MODULESHOME:+$MODULESHOME/init/bash}" \
             /usr/share/Modules/init/bash \
             /etc/profile.d/modules.sh \
             /usr/share/lmod/lmod/init/bash \
             /etc/profile.d/lmod.sh; do
        if [ -n "$f" ] && [ -f "$f" ]; then
            # shellcheck disable=SC1090
            . "$f"
            break
        fi
    done
fi

if ! type module >/dev/null 2>&1; then
    echo "load_modules.bash: there is no 'module' command here. This script is for the"
    echo "University of Michigan servers. Elsewhere, see hw/pdk/README.md."
    return 1 2>/dev/null || exit 1
fi

module unload innovus 2>/dev/null
# Innovus 21.14: the version every supervisor APR run used.
module load innovus/21.14.000
module load synopsys-synth/2023.12-SP5
module load calibre/2025.2_14.11_aok
