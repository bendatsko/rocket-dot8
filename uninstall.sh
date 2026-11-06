#!/usr/bin/env bash
# uninstall.sh - removes what install.sh installed on this computer.
#
#   ./uninstall.sh
#
# Removed, when present:
#   ~/.rocket-dot8-tools   the tools install.sh put in the home folder on
#                          servers without sudo (or ROCKET_DOT8_TOOLS)
#   ~/spike-dot8           Spike with the coprocessor (binaries and source)
#   ~/.local               Verilator 5 that install.sh built from source
#                          (only Verilator's own files there)
#   the lines install.sh added to your shell start-up file (.bashrc, .zshrc
#   or .bash_profile)
#   the packages install.sh installed for this project alone: Verilator,
#   Icarus Verilog, Yosys, dtc and the RISC-V GCC (asks for your password)
#
# Kept, because other things on the computer use them: the C/C++ compiler,
# make, git, Python 3, Java, curl, Homebrew, WSL and Ubuntu. Remove those
# yourself if you want them gone.
#
# What was built inside this folder is "make nuke" (run it first if you
# want the folder back to source only).

set -euo pipefail

say()  { printf '\n==> %s\n' "$*"; }
note() { printf '    %s\n' "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }

if [ $# -gt 0 ]; then
    case "$1" in
        -h|--help) sed -n '2,22s/^# \{0,1\}//p' "$0"; exit 0 ;;
        *) echo "uninstall.sh takes no options (see --help)."; exit 1 ;;
    esac
fi

# --- Folders in the home folder ----------------------------------------------

TOOLS="${ROCKET_DOT8_TOOLS:-$HOME/.rocket-dot8-tools}"
if [ -d "$TOOLS" ]; then
    say "Removing $TOOLS"
    rm -rf "$TOOLS"
fi

if [ -d "$HOME/spike-dot8" ]; then
    say "Removing ~/spike-dot8 (Spike)"
    rm -rf "$HOME/spike-dot8"
fi

if [ -x "$HOME/.local/bin/verilator" ]; then
    say "Removing Verilator from ~/.local"
    rm -f "$HOME/.local/bin"/verilator*
    rm -rf "$HOME/.local/share/verilator"
    rm -rf "$HOME/.local/share/pkgconfig/verilator.pc" "$HOME/.local/share/man/man1"/verilator*
fi

# --- Lines added to the shell start-up file -----------------------------------
# install.sh (and the older setup.sh) wrote a comment line and then the line:
#   # added by rocket-dot8 install.sh
#   export PATH="$HOME/.local/bin:$PATH"

for rc in "$HOME/.bashrc" "$HOME/.bash_profile" "$HOME/.zshrc"; do
    [ -f "$rc" ] || continue
    if grep -q '^# added by rocket-dot8 ' "$rc"; then
        say "Removing the lines install.sh added to $rc"
        cp "$rc" "$rc.rocket-dot8-backup"
        awk '
            /^# added by rocket-dot8 / { skip = 1; next }
            skip == 1 { skip = 0; next }
            { print }
        ' "$rc.rocket-dot8-backup" > "$rc"
        note "the old file is $rc.rocket-dot8-backup"
    fi
done

# --- Packages ------------------------------------------------------------------

OS="$(uname -s)"
PM=""
case "$OS" in
    Darwin) have brew && PM=brew ;;
    Linux)
        if [ "$(id -u)" -eq 0 ] || have sudo; then
            if have apt-get; then PM=apt
            elif have dnf; then PM=dnf
            elif have pacman; then PM=pacman
            fi
        fi ;;
esac
SUDO=""
if [ -n "$PM" ] && [ "$PM" != brew ] && [ "$(id -u)" -ne 0 ]; then SUDO=sudo; fi

pm_installed() {
    case "$PM" in
        apt) dpkg -s "$1" >/dev/null 2>&1 ;;
        dnf) rpm -q "$1" >/dev/null 2>&1 ;;
        pacman) pacman -Qi "$1" >/dev/null 2>&1 ;;
        brew) brew list --formula "$1" >/dev/null 2>&1 ;;
    esac
}

pm_remove() {
    [ $# -eq 0 ] && return
    note "removing: $*"
    case "$PM" in
        apt) $SUDO env DEBIAN_FRONTEND=noninteractive apt-get remove -y "$@" ;;
        dnf) $SUDO dnf remove -y "$@" ;;
        pacman) $SUDO pacman -Rs --noconfirm "$@" ;;
        brew) brew uninstall "$@" ;;
    esac
}

if [ -n "$PM" ]; then
    case "$PM" in
        apt)    candidates="verilator iverilog yosys device-tree-compiler gcc-riscv64-unknown-elf gcc-riscv64-linux-gnu" ;;
        dnf)    candidates="verilator iverilog yosys dtc gcc-riscv64-linux-gnu binutils-riscv64-linux-gnu" ;;
        pacman) candidates="verilator iverilog yosys dtc riscv64-elf-gcc riscv64-elf-binutils" ;;
        brew)   candidates="verilator icarus-verilog yosys dtc riscv64-elf-gcc" ;;
    esac
    remove=""
    for p in $candidates; do
        if pm_installed "$p"; then remove="$remove $p"; fi
    done
    if [ -n "$remove" ]; then
        say "Removing the packages install.sh installed for this project ($PM)"
        # shellcheck disable=SC2086
        pm_remove $remove
    fi
fi

say "Uninstall finished."
note "Kept: the C/C++ compiler, make, git, Python 3, Java, curl$( [ "$PM" = brew ] && echo ', Homebrew')."
note "What make built inside this folder: make nuke"
