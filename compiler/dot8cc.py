#!/usr/bin/env python3
"""Compile one C file for RV64GC with the optional Rocket DOT8 pass."""

import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


HERE = Path(__file__).resolve().parent
TARGET = ["--target=riscv64-unknown-elf", "-march=rv64gc", "-mabi=lp64d",
          "-mcmodel=medany"]
FLAGS = ["-std=gnu11", "-ffreestanding", "-fno-pie", "-ffunction-sections",
         "-fdata-sections", "-fno-unwind-tables", "-fno-asynchronous-unwind-tables"]
CANONICALIZE = "function(mem2reg,simplifycfg),cgscc(inline),function(simplifycfg,loop-simplify,lcssa)"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("-o", "--output", type=Path, required=True)
    parser.add_argument("--clang", default=os.environ.get("CLANG", "clang"))
    parser.add_argument("--opt", default=os.environ.get("OPT", "opt"))
    parser.add_argument("--llvm-link", default=os.environ.get("LLVM_LINK"),
                        help="LLVM linker (defaults to the executable beside opt)")
    parser.add_argument("--plugin", type=Path, default=HERE / "build/Dot8Pass.so")
    parser.add_argument("--enable-dot8", action="store_true")
    parser.add_argument("--emit", choices=["object", "assembly", "ir"], default="object")
    parser.add_argument("-I", dest="includes", action="append", default=[])
    parser.add_argument("-D", dest="defines", action="append", default=[])
    args = parser.parse_args()
    cc = [args.clang, *TARGET, *FLAGS]
    source_flags = [*("-I" + i for i in args.includes), *("-D" + d for d in args.defines)]

    # Inline small functions before loop recognition to expose reductions that
    # the source expresses as calls from an enclosing loop. Both builds run
    # the same early pipeline and optimizer for a fair comparison.
    with tempfile.TemporaryDirectory(prefix="dot8cc-", dir=args.output.parent) as tmp:
        raw = Path(tmp) / "input.ll"
        compiler_ir = raw
        lowered = args.output if args.emit == "ir" else Path(tmp) / "lowered.ll"
        emit_ir = [*cc, "-O1", "-Xclang", "-disable-llvm-passes", "-S", "-emit-llvm"]
        subprocess.run([*emit_ir, *source_flags, args.source, "-o", raw], check=True)

        plugin = []
        pipeline = CANONICALIZE
        if args.enable_dot8:
            llvm_link = args.llvm_link
            if llvm_link is None:
                opt_path = shutil.which(args.opt)
                if opt_path is None:
                    parser.error(f"opt executable not found: {args.opt}")
                opt_name = Path(opt_path).name
                version_suffix = opt_name[3:] if opt_name.startswith("opt-") else ""
                llvm_link = str(Path(opt_path).with_name("llvm-link" + version_suffix))
            dispatch = Path(tmp) / "dispatch.ll"
            compiler_ir = Path(tmp) / "linked.bc"
            subprocess.run([*emit_ir, HERE / "dot8_dispatch.c", "-o", dispatch], check=True)
            subprocess.run([llvm_link, "--internalize", raw, dispatch, "-o", compiler_ir], check=True)
            plugin = [f"-load-pass-plugin={args.plugin}"]
            pipeline += ",dot8,always-inline"
        subprocess.run([args.opt, *plugin, f"-passes={pipeline}", "-verify-each",
                        "-S", compiler_ir, "-o", lowered], check=True)
        if args.emit != "ir":
            kind = "-S" if args.emit == "assembly" else "-c"
            subprocess.run([*cc, "-O2", kind, lowered, "-o", args.output], check=True)


if __name__ == "__main__":
    main()
