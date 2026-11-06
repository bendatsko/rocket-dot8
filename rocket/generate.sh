#!/usr/bin/env bash
# generate.sh - turn the two Rocket designs into Verilog.
#
#   ./rocket/generate.sh
#
# The two designs are in rocket/Dot8Config.scala:
#   rocket/generated/baseline/   "before": the stock Rocket core
#   rocket/generated/dot8/       "after": Rocket with our coprocessor
# Each folder gets the Verilog of the whole design, RocketTop.sv (a wrapper
# with simple port names, see make_wrapper.py), the design's memory map
# (design.dts), and VERSION.txt.
#
# You normally never run this by hand: make runs it the first time, and
# "make" runs it again whenever hw/Dot8RoCC.v, rocket/Dot8Config.scala or this
# script changes ("make rocket-verilog" does only that check). The results
# stay on your computer; rocket/generated is not committed to git.
#
# Why this step exists: Rocket is written in Chisel, a hardware language built
# on Scala, so its Verilog has to be produced by running Chisel once. This
# uses rocket-chip itself (the official Rocket repository), not Chipyard:
#   1. download rocket-chip (a fixed version), mill (its build tool) and
#      firtool (the Chisel-to-Verilog compiler)
#   2. compile rocket-chip with our two files added; mill downloads Scala and
#      Chisel the first time
#   3. run it: it builds each design described in Dot8Config.scala
#   4. firtool writes the Verilog
#   5. copy the Verilog into rocket/generated/<design>/ and write RocketTop.sv
#
# Needs: Java 11 or newer (17 recommended; install.sh installs it),
# git, curl, tar, python3. Runs on Linux x86-64 and macOS (Apple Silicon Macs
# use the Intel firtool through Rosetta). The first run takes about 15 minutes
# and about 1 GB of disk (in rocket/.work); later runs are faster. Needs about 6 GB
# of RAM.

set -euo pipefail

ROCKET_CHIP_COMMIT=ece7b9ad544b07df39cd13b6fd7236562a26355d   # Sept 2026, the version Chipyard 1.15 uses
CHISEL_VERSION=6.7.0                                         # the version this rocket-chip builds with
MILL_VERSION=0.11.1                                          # the version rocket-chip's own build uses
FIRTOOL_VERSION=1.75.0                                       # the version Chipyard 1.15 uses with this rocket-chip

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$HERE")"
WORK="${WORK:-$HERE/.work}"       # downloads and build files (not committed)
OUT="$HERE/generated"
JVM_OPTS="-Xss16m -Xmx4g"

say() { printf '\n==> %s\n' "$*"; }
die() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }

# --- 0. Check the tools ----------------------------------------------------

# Homebrew's Java (macOS) is not on the PATH by default.
if ! java -version >/dev/null 2>&1 && command -v brew >/dev/null 2>&1; then
    for v in openjdk@17 openjdk@21 openjdk; do
        if [ -x "$(brew --prefix)/opt/$v/bin/java" ]; then
            export PATH="$(brew --prefix)/opt/$v/bin:$PATH"
            break
        fi
    done
fi

for tool in java git curl tar python3; do
    command -v "$tool" >/dev/null 2>&1 || die "$tool is not installed. Run ./install.sh first."
done
JAVA_MAJOR="$(java -version 2>&1 | sed -n 's/.*version "\([0-9]*\).*/\1/p' | head -1)"
if [ -z "$JAVA_MAJOR" ] || [ "$JAVA_MAJOR" -lt 11 ]; then
    die "Java 11 or newer is needed (found: $(java -version 2>&1 | head -1)). Run ./install.sh."
fi
if [ "$JAVA_MAJOR" -gt 21 ]; then
    echo "Note: this is Java $JAVA_MAJOR. The build is known to work with Java 17. If step 2 fails, install Java 17."
fi

case "$(uname -s)-$(uname -m)" in
    Linux-x86_64)               FIRTOOL_ASSET=firrtl-bin-linux-x64.tar.gz ;;
    Darwin-x86_64|Darwin-arm64) FIRTOOL_ASSET=firrtl-bin-macos-x64.tar.gz ;;
    *) die "firtool has no download for $(uname -s) $(uname -m). Use the "Full run" GitHub Action instead (see the README)." ;;
esac

mkdir -p "$WORK"
WORK="$(cd "$WORK" && pwd)"        # rocket-chip needs absolute paths
RC="$WORK/rocket-chip"

# --- 1. Downloads ----------------------------------------------------------

say "1/5  Downloading rocket-chip, mill and firtool"

# Only the one rocket-chip version we need, without its history (much smaller
# and faster than a full clone). Network hiccups get two more tries.
retry() {
    local n
    for n in 1 2 3; do
        "$@" && return 0
        [ "$n" = 3 ] || { echo "(download failed, trying again in 10 seconds)"; sleep 10; }
    done
    return 1
}
RC_URL=https://github.com/chipsalliance/rocket-chip.git
if [ ! -d "$RC/.git" ]; then
    git init -q "$RC"
fi
# Set the address every time: a run cut short (or one with an older git)
# can leave the folder without it.
git -C "$RC" remote remove origin >/dev/null 2>&1 || true
git -C "$RC" remote add origin "$RC_URL"
retry git -C "$RC" fetch --depth 1 origin "$ROCKET_CHIP_COMMIT" || die "could not download rocket-chip"
git -C "$RC" checkout --quiet --force FETCH_HEAD
git -C "$RC" clean -fdxq -e out/
retry git -C "$RC" submodule update --init --depth 1 || die "could not download rocket-chip's parts (submodules)"

MILL="$WORK/mill-$MILL_VERSION"
if [ ! -x "$MILL" ]; then
    curl -fL --retry 3 -o "$MILL.part" "https://github.com/com-lihaoyi/mill/releases/download/$MILL_VERSION/$MILL_VERSION-assembly"
    chmod +x "$MILL.part"
    mv "$MILL.part" "$MILL"
fi

FIRTOOL="$WORK/firtool-$FIRTOOL_VERSION/bin/firtool"
if [ ! -x "$FIRTOOL" ]; then
    curl -fL --retry 3 -o "$WORK/firtool.tar.gz" "https://github.com/llvm/circt/releases/download/firtool-$FIRTOOL_VERSION/$FIRTOOL_ASSET"
    tar -xzf "$WORK/firtool.tar.gz" -C "$WORK"
    rm -f "$WORK/firtool.tar.gz"
fi
"$FIRTOOL" --version >/dev/null 2>&1 || die "firtool does not run. On an Apple Silicon Mac, install Rosetta first: softwareupdate --install-rosetta"

# --- 2. Add our files and compile rocket-chip ------------------------------

say "2/5  Compiling rocket-chip with the dot8 coprocessor (first time: about 10 minutes)"

mkdir -p "$RC/src/main/scala/dot8" "$RC/src/main/resources/vsrc"
cp "$HERE/Dot8Config.scala" "$RC/src/main/scala/dot8/Dot8Config.scala"
cp "$REPO/hw/Dot8RoCC.v" "$RC/src/main/resources/vsrc/Dot8RoCC.v"
printf -- '-Xss16m\n-Xmx4g\n' > "$RC/.mill-jvm-opts"

(cd "$RC" && "$MILL" -i "rocketchip[$CHISEL_VERSION].assembly")
JAR="$RC/out/rocketchip/$CHISEL_VERSION/assembly.dest/out.jar"
[ -f "$JAR" ] || JAR="$(find "$RC/out" -path '*rocketchip*assembly.dest/out.jar' | head -1)"
[ -n "$JAR" ] && [ -f "$JAR" ] || die "mill finished but the rocket-chip jar was not found under $RC/out"

# --- 3 to 5, once per design ------------------------------------------------

# build_design <name> <config>: elaborate, run firtool, and copy the result
# into rocket/generated/<name>/.
build_design() {
    local name="$1" config="$2"
    local elab="$WORK/elaborate-$name"
    local vout="$WORK/verilog-$name"
    local out="$OUT/$name"

    say "3/5  $name: building the design (ExampleRocketSystem with $config)"
    rm -rf "$elab"
    mkdir -p "$elab"
    # Run from the rocket-chip folder: the design reads ./bootrom/bootrom.img.
    # shellcheck disable=SC2086
    (cd "$RC" && java $JVM_OPTS -jar "$JAR" \
        --dir "$elab" \
        --top freechips.rocketchip.system.ExampleRocketSystem \
        --config "$config" > "$elab/elaborate.log")

    local fir top anno
    fir="$(ls "$elab"/*.fir | head -1)"
    top="$(basename "$fir" .fir)"
    anno="$elab/$top.anno.json"
    [ -f "$anno" ] || die "missing $anno"

    say "4/5  $name: writing Verilog with firtool"
    rm -rf "$vout"
    "$FIRTOOL" "$fir" \
        --format=fir \
        --annotation-file="$anno" \
        --disable-annotation-unknown \
        --disable-annotation-classless \
        --lowering-options=emittedLineLength=2048,noAlwaysComb,disallowLocalVariables,verifLabels,disallowPortDeclSharing,locationInfoStyle=wrapInAtSquareBracket \
        --split-verilog \
        -o "$vout"

    say "5/5  $name: copying into rocket/generated/$name"
    rm -rf "$out"
    mkdir -p "$out"

    # firtool lists the design's files in filelist.f and the Verilog files that
    # came with the design (Dot8RoCC.v and rocket-chip's own) in
    # firrtl_black_box_resource_files.f. Copy exactly those, flattened into one
    # folder, and stop if two share a name.
    local lists="$vout/filelist.f"
    [ -f "$vout/filelist.f" ] || die "firtool did not write filelist.f"
    [ -f "$vout/firrtl_black_box_resource_files.f" ] && lists="$lists $vout/firrtl_black_box_resource_files.f"
    # shellcheck disable=SC2086
    cat $lists | sed 's/[[:space:]]*$//' | grep -E '\.(sv|v)$' | while read -r f; do
        case "$f" in
            /*) src="$f" ;;
            *) src="$vout/${f#./}" ;;
        esac
        [ -f "$src" ] || die "file listed by firtool not found: $src"
        fname="$(basename "$src")"
        [ ! -e "$out/$fname" ] || die "two generated files are both named $fname"
        cp "$src" "$out/$fname"
    done
    [ -f "$out/$top.sv" ] || die "firtool did not write $top.sv"
    if [ "$name" = dot8 ]; then
        [ -f "$out/Dot8RoCC.v" ] || die "Dot8RoCC.v is missing from the dot8 design: the coprocessor was not attached"
    else
        [ ! -f "$out/Dot8RoCC.v" ] || die "the baseline design contains the coprocessor; it should be the stock core"
    fi

    local dts
    dts="$(ls "$elab"/*.dts 2>/dev/null | head -1 || true)"
    [ -n "$dts" ] && cp "$dts" "$out/design.dts"

    python3 "$HERE/make_wrapper.py" "$out/$top.sv" "$out/RocketTop.sv"

    {
        echo "Generated by rocket/generate.sh on $(date -u '+%Y-%m-%d %H:%M UTC')"
        echo "design       $name: $top with $config"
        echo "rocket-chip  $ROCKET_CHIP_COMMIT"
        echo "chisel       $CHISEL_VERSION"
        echo "firtool      $FIRTOOL_VERSION"
        if [ "$name" = dot8 ]; then
            echo "Dot8RoCC.v   $(git -C "$REPO" hash-object hw/Dot8RoCC.v 2>/dev/null || echo unknown) (git hash of hw/Dot8RoCC.v)"
        fi
        echo "files        $(find "$out" -maxdepth 1 \( -name '*.sv' -o -name '*.v' \) | wc -l | tr -d ' ')"
    } > "$out/VERSION.txt"
    cat "$out/VERSION.txt"
}

mkdir -p "$OUT"
# Remove Verilog left at the top of rocket/generated by older versions of this script.
find "$OUT" -maxdepth 1 \( -name '*.sv' -o -name '*.v' -o -name '*.dts' -o -name 'VERSION.txt' \) -delete

build_design baseline dot8.BaselineConfig
build_design dot8 dot8.Dot8Config

say "Done. Next: make"
