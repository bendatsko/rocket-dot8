#!/usr/bin/env bash
# setup.sh - installs and prepares everything rocket-dot8 needs, on Linux or
# macOS. After it finishes, "make" runs every test and benchmark.
#
#   ./setup.sh                    everything below, then the quick tests
#   ./setup.sh --build-verilator  build Verilator 5.020 from source even if
#                                 the system has a package for it
#   ./setup.sh --no-check         skip the quick tests at the end
#
# Windows: run setup.bat instead. It sets up Ubuntu inside Windows (WSL) and
# runs this script there.
#
# What it installs or builds:
#   Verilator 5      simulates the Rocket core and runs the coprocessor testbench
#   Icarus Verilog   runs the coprocessor testbench
#   RISC-V GCC       compiles the benchmark for Rocket
#   make, a C/C++ compiler, git, Python 3, Yosys, dtc
#   Java 17          makes the Rocket Verilog (rocket/generate.sh)
#   Spike            built with the coprocessor model, into ~/spike-dot8
#   Rocket Verilog   both designs (stock and with dot8), into rocket/generated
#
# The first run takes a while (roughly 30 to 60 minutes: building Spike and
# making the Rocket Verilog are the slow parts). Running it again is quick:
# anything already installed or built is left alone.
#
# Supported: Ubuntu/Debian (apt), Fedora (dnf), Arch/Manjaro (pacman),
# macOS (Homebrew; installed if missing). Asks for your password (sudo) to
# install packages.
#
# Shared Linux servers where you cannot install packages (no sudo), such as
# the University of Michigan EECS servers: everything goes into your home
# folder instead, from conda-forge's prebuilt packages, with no sudo. That
# takes about 4 GB, in ~/.rocket-dot8-tools (another folder: set
# ROCKET_DOT8_TOOLS before running this, and when running make). "make"
# finds the tools there by itself. On the UMich servers this script also
# loads the chip-layout tool modules (hw/load_modules.bash).

set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
VERILATOR_TAG=v5.020        # the version everything here was tested with
SPIKE_BIN="$HOME/spike-dot8/bin/spike"

SUDO=""
BUILD_VERILATOR=0
RUN_CHECK=1

for arg in "$@"; do
    case "$arg" in
        --build-verilator) BUILD_VERILATOR=1 ;;
        --no-check) RUN_CHECK=0 ;;
        # Older options: everything they added is now always installed.
        --spike|--java|--yosys|--all) ;;
        -h|--help) sed -n '2,29s/^# \{0,1\}//p' "$0"; exit 0 ;;
        *) echo "Unknown option: $arg (try --help)"; exit 1 ;;
    esac
done

say()  { printf '\n==> %s\n' "$*"; }
note() { printf '    %s\n' "$*"; }
die()  { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

ncpu() { getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2; }

# Add a line to the shell's startup file (once), and apply it now.
add_to_shell_startup() {
    local line="$1"
    local rc
    case "$(basename "${SHELL:-bash}")" in
        zsh) rc="$HOME/.zshrc" ;;
        *) if [ "$(uname -s)" = Darwin ]; then rc="$HOME/.bash_profile"; else rc="$HOME/.bashrc"; fi ;;
    esac
    touch "$rc"
    if ! grep -qxF "$line" "$rc"; then
        printf '\n# added by rocket-dot8 setup.sh\n%s\n' "$line" >> "$rc"
        note "added to $rc: $line"
    fi
    eval "$line"
}

# --- Which system is this? -------------------------------------------------

# A module system (the "module" command) means a shared server, such as the
# University of Michigan EECS servers.
HAVE_MODULES=0
if type module >/dev/null 2>&1 || [ -n "${MODULESHOME:-}" ] \
   || [ -f /usr/share/Modules/init/bash ] || [ -f /etc/profile.d/modules.sh ] \
   || [ -f /usr/share/lmod/lmod/init/bash ]; then
    HAVE_MODULES=1
fi

OS="$(uname -s)"
case "$OS" in
    Darwin) PM=brew ;;
    Linux)
        # Packages need root or sudo. On a shared server, or without sudo,
        # the tools go into the home folder instead (PM=home, below).
        if [ "$HAVE_MODULES" = 1 ] || { [ "$(id -u)" -ne 0 ] && ! have sudo; }; then PM=home
        elif have apt-get; then PM=apt
        elif have dnf; then PM=dnf
        elif have pacman; then PM=pacman
        else PM=home
        fi ;;
    *) die "This script is for Linux and macOS. On Windows, run setup.bat." ;;
esac

if [ "$PM" != brew ] && [ "$PM" != home ]; then
    if [ "$(id -u)" -eq 0 ]; then
        SUDO=""
    else
        SUDO="sudo"
    fi
fi

IN_WSL=0
if [ "$OS" = Linux ] && grep -qi microsoft /proc/version 2>/dev/null; then
    IN_WSL=1
fi

if [ "$PM" = home ]; then
    say "System: $OS, no package installs here: the tools go into your home folder"
else
    say "System: $OS, package manager: $PM$( [ $IN_WSL = 1 ] && echo ', inside WSL (Windows)')"
fi

# --- University of Michigan servers: chip-layout tool modules ----------------
# Design Compiler, Innovus and Calibre, for "make layout" (which also loads
# them by itself). Loaded here so the check at the end shows them.

if [ "$HAVE_MODULES" = 1 ] && [ -f "$HERE/hw/load_modules.bash" ]; then
    say "Loading the chip-layout tool modules (hw/load_modules.bash)"
    set +eu
    # shellcheck disable=SC1091
    source "$HERE/hw/load_modules.bash"
    modules_rc=$?
    set -eu
    if [ "$modules_rc" != 0 ] || ! have dc_shell; then
        note "The modules did not load. If you are on the UMich servers, run eecstokens"
        note "and aklog, then ./setup.sh again. Only make layout needs them."
    fi
fi

# --- No package installs: tools into the home folder -------------------------
# conda-forge's prebuilt packages, installed with micromamba (one program,
# no sudo, no system changes). Versions are pinned to the ones this project
# was tested with. Nothing outside $TOOLS changes; delete that folder to
# remove them all.

TOOLS="${ROCKET_DOT8_TOOLS:-$HOME/.rocket-dot8-tools}"
MICROMAMBA_URL=https://conda.anaconda.org/conda-forge/linux-64/micromamba-2.10.0-0.tar.bz2
MICROMAMBA_SHA256=9a97976244929bbae28fb1fae504e74a3e7e6d1932870e3a03321f01b7fbd07b
# git too: rocket/generate.sh needs a newer git than some servers have
# (the UMich servers' git has no "git -C").
HOME_PACKAGES="verilator=5.054 iverilog=13_0 openjdk=17 dtc=1.7.2 yosys=0.69 make=4.4.1
               gcc=16.2.0 gxx=16.2.0 gcc_linux-riscv64=16.2.0 git=2.56.0"

install_home_tools() {
    local env="$TOOLS/env" mamba="$TOOLS/mamba/bin/micromamba" free_kb tmp
    [ "$(uname -m)" = x86_64 ] || die "Installing into the home folder works on x86-64 Linux only (this is $(uname -m))."
    for t in curl tar bzip2 git make; do
        have "$t" || die "$t is missing, and this script cannot install it without sudo."
    done
    mkdir -p "$TOOLS"
    if [ ! -x "$env/bin/verilator" ]; then
        free_kb="$(df -Pk "$TOOLS" | awk 'NR==2 {print $4}')"
        if [ -n "$free_kb" ] && [ "$free_kb" -lt 4500000 ]; then
            die "The tools need about 4.5 GB in $TOOLS, but only $((free_kb / 1024)) MB is free there.
Free some space, or put them on a bigger disk: ROCKET_DOT8_TOOLS=/path/to/folder ./setup.sh
(then run make with the same ROCKET_DOT8_TOOLS)."
        fi
    fi
    if [ ! -x "$mamba" ]; then
        note "downloading micromamba (the installer) from conda-forge"
        tmp="$(mktemp -d)"
        curl -fsSL "$MICROMAMBA_URL" -o "$tmp/micromamba.tar.bz2"
        if have sha256sum; then
            echo "$MICROMAMBA_SHA256  $tmp/micromamba.tar.bz2" | sha256sum -c - >/dev/null \
                || die "The micromamba download does not match its checksum."
        fi
        mkdir -p "$TOOLS/mamba"
        tar -xjf "$tmp/micromamba.tar.bz2" -C "$TOOLS/mamba" bin/micromamba
        rm -rf "$tmp"
    fi
    # micromamba looks for a CUDA install to describe the machine, and stops
    # with "Permission denied [/usr/local/cuda/version.json]" on servers where
    # that folder is closed to users. Nothing here uses CUDA: tell it so.
    export CONDA_OVERRIDE_CUDA=""
    # shellcheck disable=SC2086
    if [ -d "$env/conda-meta" ]; then
        "$mamba" install -y -r "$TOOLS/mamba" -p "$env" -c conda-forge --override-channels $HOME_PACKAGES \
            || die "Installing the tools into $env failed (see above)."
    else
        note "installing into $env (several minutes):"
        note "  Verilator, Icarus Verilog, Java 17, dtc, Yosys, make, GCC, RISC-V GCC, git"
        "$mamba" create -y -r "$TOOLS/mamba" -p "$env" -c conda-forge --override-channels $HOME_PACKAGES \
            || die "Installing the tools into $env failed (see above)."
    fi
    "$mamba" clean -a -y -r "$TOOLS/mamba" >/dev/null 2>&1 || true
    # conda-forge's RISC-V GCC is named riscv64-conda-linux-gnu-gcc. The
    # benchmark Makefile looks for riscv64-linux-gnu-gcc (the same kind of
    # compiler) among others, so give it that name too.
    for t in gcc objcopy objdump; do
        ln -sf "riscv64-conda-linux-gnu-$t" "$env/bin/riscv64-linux-gnu-$t"
    done
    export PATH="$env/bin:$PATH"
    hash -r
}

if [ "$PM" = home ]; then
    say "Installing the tools into $TOOLS"
    install_home_tools
fi

# --- Package-manager helpers -----------------------------------------------

pm_update_done=0
pm_update() {
    [ "$pm_update_done" = 1 ] && return
    case "$PM" in
        apt) $SUDO env DEBIAN_FRONTEND=noninteractive apt-get update ;;
        pacman) $SUDO pacman -Sy --noconfirm ;;
        *) ;;
    esac
    pm_update_done=1
}

pm_install() {
    [ $# -eq 0 ] && return
    note "installing: $*"
    case "$PM" in
        apt) $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y "$@" ;;
        dnf) $SUDO dnf install -y "$@" ;;
        pacman) $SUDO pacman -S --needed --noconfirm "$@" ;;
        brew) brew install "$@" ;;
    esac
}

pm_has_package() {
    case "$PM" in
        apt) apt-cache show "$1" >/dev/null 2>&1 ;;
        dnf) dnf info "$1" >/dev/null 2>&1 ;;
        pacman) pacman -Si "$1" >/dev/null 2>&1 ;;
        brew) brew info "$1" >/dev/null 2>&1 ;;
    esac
}

# Install the first of the given packages that exists on this system.
pm_install_first() {
    local p
    for p in "$@"; do
        if pm_has_package "$p"; then
            pm_install "$p"
            return 0
        fi
    done
    return 1
}

# --- macOS: Command Line Tools and Homebrew --------------------------------

if [ "$PM" = brew ]; then
    if ! xcode-select -p >/dev/null 2>&1; then
        say "Installing Apple's Command Line Tools (compiler, make, git)"
        xcode-select --install || true
        die "Finish the Command Line Tools install in the window that opened, then run ./setup.sh again."
    fi
    for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
        if ! have brew && [ -x "$b" ]; then
            eval "$("$b" shellenv)"
        fi
    done
    if ! have brew; then
        say "Installing Homebrew (the macOS package manager)"
        /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
        for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
            if [ -x "$b" ]; then
                add_to_shell_startup "eval \"\$($b shellenv)\""
                break
            fi
        done
        have brew || die "Homebrew did not install. See https://brew.sh"
    fi
fi

# --- The tools everyone needs ----------------------------------------------

if [ "$PM" != home ]; then
say "Installing the basic tools"
pm_update
case "$PM" in
    apt)
        pm_install build-essential git make python3 curl ca-certificates iverilog verilator
        pm_install_first gcc-riscv64-unknown-elf gcc-riscv64-linux-gnu \
            || die "no RISC-V GCC package found"
        ;;
    dnf)
        pm_install gcc gcc-c++ make git python3 curl iverilog verilator
        pm_install_first gcc-riscv64-linux-gnu || die "no RISC-V GCC package found"
        pm_install_first binutils-riscv64-linux-gnu || true
        ;;
    pacman)
        pm_install base-devel git python curl iverilog verilator riscv64-elf-gcc riscv64-elf-binutils
        ;;
    brew)
        pm_install verilator icarus-verilog riscv64-elf-gcc
        ;;
esac
fi

# --- Verilator 5 -----------------------------------------------------------
# Rocket's simulation and the testbench need Verilator 5. Older systems
# (Ubuntu 22.04, Debian 11) only package Verilator 4, so build it there.

verilator_major() {
    verilator --version 2>/dev/null | awk '{print $2}' | cut -d. -f1
}

if [ "$PM" = home ] || { [ "$BUILD_VERILATOR" = 0 ] && have verilator && [ "$(verilator_major)" -ge 5 ] 2>/dev/null; }; then
    :
elif [ "$PM" = brew ]; then
    die "Homebrew's Verilator is not version 5 or newer: $(verilator --version 2>&1 | head -1)"
else
    say "Building Verilator $VERILATOR_TAG from source into ~/.local (10-20 minutes)"
    case "$PM" in
        apt) pm_install autoconf flex bison help2man perl libfl2 libfl-dev zlib1g-dev ;;
        dnf) pm_install autoconf flex bison help2man perl zlib-devel ;;
        pacman) pm_install autoconf flex bison help2man perl zlib ;;
    esac
    tmp="$(mktemp -d)"
    git clone --depth 1 --branch "$VERILATOR_TAG" https://github.com/verilator/verilator.git "$tmp/verilator"
    (
        cd "$tmp/verilator"
        unset VERILATOR_ROOT
        autoconf
        ./configure --prefix="$HOME/.local"
        make -j"$(ncpu)"
        make install
    )
    rm -rf "$tmp"
    add_to_shell_startup 'export PATH="$HOME/.local/bin:$PATH"'
    hash -r
fi

# --- Yosys, dtc, Java --------------------------------------------------------

if [ "$PM" != home ]; then
say "Installing Yosys, dtc and Java"
pm_install yosys
case "$PM" in
    apt) pm_install device-tree-compiler ;;
    *) pm_install dtc ;;
esac
# Java 11 or newer, but not on macOS, where "java" with no Java installed
# opens an install pop-up (Homebrew's Java is checked by brew itself).
java_ok() {
    local v
    v="$(java -version 2>&1 | sed -n 's/.*version "\([0-9]*\).*/\1/p' | head -1)"
    [ -n "$v" ] && [ "$v" -ge 11 ]
}
if [ "$PM" = brew ] || ! java_ok; then
    case "$PM" in
        apt) pm_install_first openjdk-17-jdk-headless openjdk-21-jdk-headless default-jdk-headless ;;
        dnf) pm_install_first java-17-openjdk-devel java-21-openjdk-devel java-latest-openjdk-devel ;;
        pacman) pm_install_first jdk17-openjdk jdk21-openjdk jdk-openjdk ;;
        brew)
            pm_install openjdk@17
            add_to_shell_startup "export PATH=\"$(brew --prefix openjdk@17)/bin:\$PATH\""
            ;;
    esac || die "no Java package found"
fi
fi

# --- Spike -------------------------------------------------------------------

if [ -x "$SPIKE_BIN" ]; then
    say "Spike with the dot8 coprocessor: already built ($SPIKE_BIN)"
else
    say "Building Spike with the dot8 coprocessor (10 to 30 minutes)"
    bash "$HERE/tools/spike-dot8/build-spike.sh"
fi

# --- Check -----------------------------------------------------------------

say "Checking the tools"

missing=0
show() {
    # show <name> <command...>: print the first line of the command's output
    local name="$1"
    shift
    local out
    if out="$("$@" 2>&1 | head -1)" && [ -n "$out" ]; then
        printf '    %-16s %s\n' "$name" "$out"
    else
        printf '    %-16s MISSING\n' "$name"
        missing=1
    fi
}

RISCV_CC=""
for p in riscv64-unknown-elf- riscv64-elf- riscv-none-elf- riscv64-linux-gnu- riscv64-unknown-linux-gnu-; do
    if have "${p}gcc"; then
        RISCV_CC="${p}gcc"
        break
    fi
done

show "make" make --version
show "C compiler" cc --version
show "C++ compiler" c++ --version
show "git" git --version
show "Python 3" python3 --version
show "Icarus Verilog" sh -c 'iverilog -V 2>&1 | grep -i "version"'
show "Verilator" verilator --version
if [ -n "$RISCV_CC" ]; then
    show "RISC-V GCC" "$RISCV_CC" --version
else
    printf '    %-16s MISSING\n' "RISC-V GCC"
    missing=1
fi
show "Java" sh -c 'java -version 2>&1 | grep -i version'
show "Yosys" yosys -V
show "dtc" dtc --version
show "Spike" sh -c "test -x '$SPIKE_BIN' && echo '$SPIKE_BIN'"

if [ "$(verilator_major)" -lt 5 ] 2>/dev/null; then
    note "Verilator is older than version 5. Run ./setup.sh --build-verilator"
    missing=1
fi

[ "$missing" = 0 ] || die "Something is missing (see above)."

if [ "$IN_WSL" = 1 ]; then
    case "$HERE" in
        /mnt/*)
            note ""
            note "Note: this folder is on the Windows drive ($HERE). It works, but"
            note "building the Rocket simulation is several times faster in Ubuntu's"
            note "own folders. See \"Windows\" in the README."
            ;;
    esac
fi

# --- Rocket Verilog ------------------------------------------------------------
# Made once on this computer, and made again by "make" whenever the design
# files change. rocket/generated is not committed to git.

say "Rocket Verilog, both designs (first time: about 15 minutes)"
verilog_ok=1
make -C "$HERE" rocket-verilog || verilog_ok=0

if [ "$RUN_CHECK" = 1 ]; then
    say "Running the project's quick tests (make check)"
    make -C "$HERE" check
fi

if [ "$verilog_ok" = 0 ]; then
    die "Setup finished, except for the Rocket Verilog: making it failed (see its
output further up). Everything else is installed, and make will try it again.
Send that output to whoever is working on rocket/generate.sh."
fi

say "Setup finished. Now run:  make"
note "That runs every test and benchmark and writes results/summary.md."
note "If a new terminal says a command is not found, close it and open a new one."
