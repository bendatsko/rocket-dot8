#!/usr/bin/env python3
"""make_wrapper.py - write RocketTop.sv, a thin wrapper around the generated
Rocket design (ExampleRocketSystem) with fixed, simple port names.

    python3 make_wrapper.py <ExampleRocketSystem.sv> <RocketTop.sv>

The module wrapped is the one named like the input file.

generate.sh runs this once, right after generating the Verilog. The harness
(harness/tb_rocket.v) only ever sees RocketTop's ports:

    clock, reset
    mem_*    Rocket's AXI4 memory port (0x8000_0000 and up, cached)
    mmio_*   Rocket's AXI4 I/O port    (0x6000_0000 - 0x7fff_ffff, uncached)

with channel names aw_, w_, b_, ar_, r_ and fixed widths (8-bit ids, 32-bit
addresses, 64-bit data). This script finds the matching ports of the
generated design, whatever the exact names and widths Chisel chose, and:

  - drives every clock input with clock and every reset input with reset
  - ties every other input (interrupts, the unused AXI slave port, ...) to 0
  - leaves every other output unconnected

It stops with an error, and prints all the design's ports, if something
expected is missing.
"""

import os
import re
import sys

# (name, width, direction seen from the core) - must match harness/tb_rocket.v
AXI = [
    ("aw_valid", 1, "output"), ("aw_ready", 1, "input"),
    ("aw_id", 8, "output"), ("aw_addr", 32, "output"), ("aw_len", 8, "output"),
    ("aw_size", 3, "output"), ("aw_burst", 2, "output"),
    ("w_valid", 1, "output"), ("w_ready", 1, "input"),
    ("w_data", 64, "output"), ("w_strb", 8, "output"), ("w_last", 1, "output"),
    ("b_valid", 1, "input"), ("b_ready", 1, "output"),
    ("b_id", 8, "input"), ("b_resp", 2, "input"),
    ("ar_valid", 1, "output"), ("ar_ready", 1, "input"),
    ("ar_id", 8, "output"), ("ar_addr", 32, "output"), ("ar_len", 8, "output"),
    ("ar_size", 3, "output"), ("ar_burst", 2, "output"),
    ("r_valid", 1, "input"), ("r_ready", 1, "output"),
    ("r_id", 8, "input"), ("r_data", 64, "input"), ("r_resp", 2, "input"),
    ("r_last", 1, "input"),
]

# Wrapper port prefix -> how the generated design names that AXI port.
PORTS = {
    "mem": r"mem_axi4(?:_\d+)?",
    "mmio": r"mmio_axi4(?:_\d+)?",
}

TOP = "ExampleRocketSystem"


def fail(msg, ports=None):
    sys.stderr.write("make_wrapper.py: " + msg + "\n")
    if ports:
        sys.stderr.write("Ports of %s:\n" % TOP)
        for name, (direction, width) in ports.items():
            sys.stderr.write("  %-6s %3d  %s\n" % (direction, width, name))
    sys.exit(1)


def read_ports(path):
    """Return {name: (direction, width)} for the module TOP, in file order."""
    text = open(path).read()
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    text = re.sub(r"//[^\n]*", "", text)
    m = re.search(r"\bmodule\s+" + TOP + r"\s*(?:#\s*\(.*?\)\s*)?\((.*?)\)\s*;", text, flags=re.S)
    if not m:
        fail("no 'module %s(' found in %s" % (TOP, path))
    ports = {}
    direction, width = None, 1
    for item in m.group(1).split(","):
        item = item.strip()
        if not item:
            continue
        pm = re.match(r"^(input|output|inout)?\s*(?:wire|logic|reg)?\s*(?:signed)?\s*"
                      r"(?:\[\s*(\d+)\s*:\s*(\d+)\s*\])?\s*([A-Za-z_][A-Za-z0-9_$]*)$", item)
        if not pm:
            fail("cannot read this port declaration: %r" % item)
        if pm.group(1):
            direction = pm.group(1)
            width = 1
            if pm.group(2) is not None:
                width = abs(int(pm.group(2)) - int(pm.group(3))) + 1
        elif pm.group(2) is not None:
            width = abs(int(pm.group(2)) - int(pm.group(3))) + 1
        if direction is None:
            fail("port %r has no direction" % pm.group(4))
        ports[pm.group(4)] = (direction, width)
    return ports


def main():
    global TOP
    if len(sys.argv) != 3:
        sys.stderr.write(__doc__)
        sys.exit(2)
    TOP = os.path.splitext(os.path.basename(sys.argv[1]))[0]
    ports = read_ports(sys.argv[1])

    conn = {}          # design port -> connection text
    extra_wires = []   # declarations for zero-extended outputs
    assigns = []
    report = []

    for prefix, pattern in PORTS.items():
        found = sorted({re.match("^(" + pattern + ")_aw_valid$", p).group(1)
                        for p in ports if re.match("^(" + pattern + ")_aw_valid$", p)})
        if len(found) != 1:
            fail("expected exactly one %s port (a name like %s_aw_valid), found %s"
                 % (prefix, pattern, found or "none"), ports)
        dut = found[0]
        report.append("%s_* <-> %s_*" % (prefix, dut))
        # Extra inputs on this port (for example "echo" fields that a memory
        # would have to send back) cannot simply be tied to 0.
        expected_inputs = set()
        for name, width, direction in AXI:
            channel, field = name.split("_", 1)
            if direction == "input":
                if field in ("valid", "ready"):
                    expected_inputs.add("%s_%s_%s" % (dut, channel, field))
                else:
                    expected_inputs.add("%s_%s_bits_%s" % (dut, channel, field))
        for p, (d, w) in ports.items():
            if p.startswith(dut + "_") and d == "input" and p not in expected_inputs:
                fail("the %s port has an input the harness does not drive: %s" % (prefix, p), ports)
        for name, width, direction in AXI:
            channel, field = name.split("_", 1)
            if field in ("valid", "ready"):
                dut_name = "%s_%s_%s" % (dut, channel, field)
            else:
                dut_name = "%s_%s_bits_%s" % (dut, channel, field)
            if dut_name not in ports:
                fail("the design has no port %s" % dut_name, ports)
            dut_dir, dut_width = ports[dut_name]
            if dut_dir != direction:
                fail("%s is an %s, expected an %s" % (dut_name, dut_dir, direction), ports)
            wrapper = "%s_%s" % (prefix, name)
            if direction == "output":
                if dut_width > width:
                    fail("%s is %d bits, more than the harness's %d" % (dut_name, dut_width, width), ports)
                if dut_width == width:
                    conn[dut_name] = wrapper
                else:
                    wire = "w_" + dut_name
                    extra_wires.append("    wire [%d:0] %s;" % (dut_width - 1, wire))
                    assigns.append("    assign %s = {%d'd0, %s};" % (wrapper, width - dut_width, wire))
                    conn[dut_name] = wire
            else:
                if dut_width == width:
                    conn[dut_name] = wrapper
                elif dut_width < width:
                    conn[dut_name] = "%s[%d:0]" % (wrapper, dut_width - 1)
                else:
                    conn[dut_name] = "{%d'd0, %s}" % (dut_width - width, wrapper)

    clocks, resets, tied, unused = [], [], [], []
    for name, (direction, width) in ports.items():
        if name in conn:
            continue
        if direction == "input" and width == 1 and (name == "clock" or name.endswith("_clock")):
            conn[name] = "clock"
            clocks.append(name)
        elif direction == "input" and width == 1 and (name == "reset" or name.endswith("_reset")):
            conn[name] = "reset"
            resets.append(name)
        elif direction == "input":
            conn[name] = "%d'd0" % width
            tied.append(name)
        else:
            conn[name] = ""
            unused.append(name)

    if not clocks:
        fail("no clock input found", ports)
    if not resets:
        fail("no reset input found", ports)

    out = []
    out.append("// RocketTop.sv - written by rocket/make_wrapper.py from %s.sv. Do not edit;" % TOP)
    out.append("// rerun generate.sh instead.")
    out.append("//")
    out.append("// Port mapping:")
    for r in report:
        out.append("//   " + r)
    out.append("//   clock -> " + ", ".join(clocks))
    out.append("//   reset -> " + ", ".join(resets))
    for r in tied:
        out.append("//   tied to 0: " + r)
    for r in unused:
        out.append("//   not used:  " + r)
    out.append("")
    out.append("module RocketTop (")
    decls = ["    input         clock", "    input         reset"]
    for prefix in PORTS:
        for name, width, direction in AXI:
            w = "      " if width == 1 else ("[%d:0]" % (width - 1)).ljust(6)
            decls.append("    %-6s %s %s_%s" % (direction, w, prefix, name))
    out.append(",\n".join(decls))
    out.append(");")
    out.append("")
    out.extend(extra_wires)
    out.extend(assigns)
    if extra_wires:
        out.append("")
    out.append("    %s dut (" % TOP)
    out.append(",\n".join("        .%s(%s)" % (n, conn[n]) for n in ports))
    out.append("    );")
    out.append("")
    out.append("endmodule")
    open(sys.argv[2], "w").write("\n".join(out) + "\n")

    print("make_wrapper.py: wrote %s" % sys.argv[2])
    for r in report:
        print("  " + r)
    print("  clock -> %s" % ", ".join(clocks))
    print("  reset -> %s" % ", ".join(resets))
    print("  %d inputs tied to 0, %d outputs not used" % (len(tied), len(unused)))


if __name__ == "__main__":
    main()
