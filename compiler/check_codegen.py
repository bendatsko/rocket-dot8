#!/usr/bin/env python3
"""Check recognition and instruction lowering before running correctness tests."""

from pathlib import Path
import re
import sys


def functions(path):
    blocks = re.findall(r"^define [^\n]*?@(\w+)\([^\n]*\{\n(.*?)^}",
                        path.read_text(), flags=re.MULTILINE | re.DOTALL)
    return dict(blocks)


def require(condition, message):
    if not condition:
        sys.exit(message)


def check_fused(body, name):
    for label, op in [("entry", "0, 0"), ("exit", "4, 2")]:
        block = re.search(rf"^dot8\.fused\.{label}:.*\n((?:  .*\n)+)", body, re.MULTILINE)
        require(block and f'asm sideeffect ".insn r 0x0B, {op},' in block[1],
                f"{name}: missing {op} instruction in fused {label}")
    require(re.search(r"br i1 %dot8\.fused\.ready, label %dot8\.fused\.entry, label %", body),
            f"{name}: fused accumulation must have a guarded fallback")
    require(re.search(r'load i64, ptr [^\n]+, align 8', body),
            f"{name}: fused loop has no aligned 64-bit loads")


def main(build):
    patterns = functions(build / "patterns.ll")
    scalar = functions(build / "patterns-scalar.ll")
    dot_call = r"\bcall\b[^\n]*@__dot8_i8_dot\("
    expected = {"product_sum", "wrapping_sum", "matrix_vector", "matrix_matrix",
                "convolution"}
    seen = {name for name, body in patterns.items() if re.search(dot_call, body)}
    require(seen == expected, f"Unexpected dot transformations: {seen ^ expected}")
    require(scalar.keys() <= patterns.keys(), "Missing user functions in accelerated IR")
    require(not any(re.search(dot_call, body) for body in scalar.values()),
            "Unrequested lowering in scalar build")
    require("asm sideeffect" not in scalar["explicit_session"],
            "Unrequested intrinsic lowering in scalar build")

    ops = re.findall(r'asm sideeffect "\.insn r 0x0B, (\d+), (\d+),',
                     patterns["explicit_session"])
    require(ops == [("0", "0"), ("3", "1"), ("3", "1"), ("4", "2")],
            f"Incorrect explicit sequence: {ops}")
    require(not re.search(r"@__dot8_(?:clear|mac|read)\b", (build / "patterns.ll").read_text()),
            "Unlowered DOT8 markers present")

    repo = functions(build / "auto.ll")
    for name in ["dot_auto", "gemv_auto", "gemm_auto", "conv3x3_auto"]:
        require(re.search(dot_call, repo[name]), f"{name}: no unaligned fallback")
        require('asm sideeffect ".insn r 0x0B, 3, 1,' in repo[name],
                f"{name}: no inline packed MAC")
    check_fused(patterns["convolution"], "direct nested convolution")
    check_fused(repo["conv3x3_auto"], "repository convolution")

    ops = re.findall(r"\.insn\s+r\s+(?:11|0x0[bB]),\s*(\d+),\s*(\d+),",
                     (build / "runtime.s").read_text())
    require(ops == [("0", "0")] + [("3", "1")] * 5 + [("4", "2")],
            f"Incorrect runtime assembly: {ops}")
    print("DOT8 code generation: 5 recognized patterns, 6 preserved patterns, "
          "inline packed loops, fused convolution, and encodings verified")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
