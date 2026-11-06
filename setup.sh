#!/usr/bin/env bash
# setup.sh - puts rocket-dot8's tools on this terminal's PATH and checks
# that every one of them works. It installs nothing and builds nothing:
# that is install.sh (once per computer) and make (whenever sources change).
#
#   source setup.sh     this terminal can then run the tools by hand:
#                       verilator, iverilog, spike, yosys, the RISC-V GCC,
#                       and on the University of Michigan servers dc_shell,
#                       innovus and calibre (hw/load_modules.bash)
#   ./setup.sh          only the check: prints every tool's version, and
#                       says what is missing
#
# "make" does not need this: it finds the tools by itself. Two terminals can
# each source this and run make at the same time, for example "make all" in
# one and "make layout" in the other: they write to different folders.
# Two "make all" at once do not work: they build the same files.
#
# What it puts on the PATH, when present:
#   ~/.rocket-dot8-tools/env/bin   the tools install.sh puts in the home folder
#                                  on servers without sudo (ROCKET_DOT8_TOOLS)
#   ~/.local/bin                   Verilator 5 built from source by install.sh
#   ~/spike-dot8/bin               Spike with the coprocessor
#   the chip-layout tool modules   on servers with a module system

# When sourced, $0 is the shell, so take the folder from BASH_SOURCE.
_rd8_here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_rd8_sourced=0
if [ "${BASH_SOURCE[0]}" != "$0" ]; then _rd8_sourced=1; fi

_rd8_have() { command -v "$1" >/dev/null 2>&1; }
_rd8_path_add() { case ":$PATH:" in *":$1:"*) ;; *) export PATH="$1:$PATH" ;; esac; }

# --- The PATH ----------------------------------------------------------------

_rd8_tools="${ROCKET_DOT8_TOOLS:-$HOME/.rocket-dot8-tools}"
[ -x "$_rd8_tools/env/bin/verilator" ] && _rd8_path_add "$_rd8_tools/env/bin"
[ -x "$HOME/.local/bin/verilator" ]    && _rd8_path_add "$HOME/.local/bin"
[ -x "$HOME/spike-dot8/bin/spike" ]    && _rd8_path_add "$HOME/spike-dot8/bin"
hash -r 2>/dev/null

# macOS: Homebrew and its Java, if the shell start-up file does not have them yet
if [ "$(uname -s)" = Darwin ]; then
    for _rd8_b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
        if ! _rd8_have brew && [ -x "$_rd8_b" ]; then eval "$("$_rd8_b" shellenv)"; fi
    done
    if _rd8_have brew && [ -d "$(brew --prefix openjdk@17 2>/dev/null)/bin" ]; then
        _rd8_path_add "$(brew --prefix openjdk@17)/bin"
    fi
fi

# Servers with a module system (University of Michigan): the chip-layout tools
_rd8_modules=0
if type module >/dev/null 2>&1 || [ -n "${MODULESHOME:-}" ] \
   || [ -f /usr/share/Modules/init/bash ] || [ -f /etc/profile.d/modules.sh ] \
   || [ -f /usr/share/lmod/lmod/init/bash ]; then
    _rd8_modules=1
    # the module system's own scripts are not written for "set -eu"
    _rd8_opts="$-"
    set +eu
    # shellcheck disable=SC1091
    source "$_rd8_here/hw/load_modules.bash" >/dev/null 2>&1
    case "$_rd8_opts" in *e*) set -e ;; esac
    case "$_rd8_opts" in *u*) set -u ;; esac
    unset _rd8_opts
fi

# --- The check -----------------------------------------------------------------

_rd8_missing=0
_rd8_show() {
    # _rd8_show <name> <command...>: the first line of the command's output
    local name="$1" out
    shift
    if out="$("$@" 2>&1 | head -1)" && [ -n "$out" ]; then
        printf '    %-16s %s\n' "$name" "$out"
    else
        printf '    %-16s MISSING\n' "$name"
        _rd8_missing=1
    fi
}

echo "rocket-dot8 tools:"
_rd8_show "make" make --version
_rd8_show "C compiler" cc --version
_rd8_show "C++ compiler" c++ --version
_rd8_show "git" git --version
_rd8_show "Python 3" python3 --version
_rd8_show "Icarus Verilog" sh -c 'iverilog -V 2>&1 | grep -i "version"'
_rd8_show "Verilator" verilator --version
_rd8_riscv=""
for _rd8_p in riscv64-unknown-elf- riscv64-elf- riscv-none-elf- riscv64-linux-gnu- riscv64-unknown-linux-gnu-; do
    if _rd8_have "${_rd8_p}gcc"; then _rd8_riscv="${_rd8_p}gcc"; break; fi
done
if [ -n "$_rd8_riscv" ]; then
    _rd8_show "RISC-V GCC" "$_rd8_riscv" --version
else
    printf '    %-16s MISSING\n' "RISC-V GCC"; _rd8_missing=1
fi
_rd8_show "Java" sh -c 'java -version 2>&1 | grep -i version'
_rd8_show "Yosys" yosys -V
_rd8_show "dtc" dtc --version
_rd8_show "Spike" sh -c 'command -v spike'
if [ "$(verilator --version 2>/dev/null | awk '{print $2}' | cut -d. -f1)" -lt 5 ] 2>/dev/null; then
    printf '    %-16s is older than version 5\n' "Verilator"; _rd8_missing=1
fi
# The chip-layout tools are not required: only make layout needs them, and
# make synth / make apr load their modules by themselves. Shown, never failed on.
if [ "$_rd8_modules" = 1 ]; then
    echo "chip-layout tools (only make layout needs them; it loads them itself):"
    for _rd8_t in dc_shell innovus calibre; do
        if _rd8_have "$_rd8_t"; then
            printf '    %-16s %s\n' "$_rd8_t" "$(command -v "$_rd8_t")"
        else
            printf '    %-16s not on the PATH now (make layout loads it; if that fails, run eecstokens and aklog)\n' "$_rd8_t"
        fi
    done
    unset _rd8_t
fi

_rd8_rc=0
if [ "$_rd8_missing" = 1 ]; then
    echo "Something is missing (see above). Run ./install.sh"
    _rd8_rc=1
elif [ "$_rd8_sourced" = 1 ]; then
    echo "Ready: the tools are on this terminal's PATH. Run: make"
else
    echo "Every tool works. To use them by hand in this terminal:  source setup.sh"
fi

unset -f _rd8_have _rd8_path_add _rd8_show
unset _rd8_here _rd8_tools _rd8_b _rd8_modules _rd8_missing _rd8_riscv _rd8_p
if [ "$_rd8_sourced" = 1 ]; then
    eval "unset _rd8_rc _rd8_sourced; return $_rd8_rc"
fi
exit $_rd8_rc
