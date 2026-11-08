#!/usr/bin/env python3
"""Renders the finished layout (the GDS from "make apr") as pictures for the
slides and the report, and counts what is in it.

    python3 hw/apr/render_gds.py                 the default GDS and folder below
    python3 hw/apr/render_gds.py <gds> <folder>  another GDS or output folder

Default GDS: hw/apr/results_tsmc16/dot8_block/dot8_block.gds
Writes, into report/generated/ by default:
  layout_die.png     the whole block as a die photo: every layer from the
                     wells up to the top metal, stacked, with the top-metal
                     power grid lit like metal
  layout_cells.png   one row of standard cells around the full adder nearest
                     the centre: diffusion with its fins, gates, contacts and
                     the first metal; each gate across the fins is a transistor
  layout_marks.json  where things are, for the slides: the close-up window,
                     the full adder in it, and the boxes that hold most of the
                     flip-flops and most of the adder cells
  layout_stats.json  the block's size, cells, flip-flops, transistors, the area
                     of the logic cells and of the fillers, decaps and taps, and
                     the timing, DRC and area numbers from the place-and-route
                     reports

The colours are chosen for looks, not taken from a photo: no real chip is
made from this block on its own.

The transistor count is the number of gates in the logic cells: each place a
poly line crosses diffusion is a gate, less the dummy gates at the cell edges
(their own layer in this kit). Checked on known cells: an inverter has 2, a
2-input NAND 4, a flip-flop 28. Fillers, decaps, tap and boundary cells are
not counted. A cell with a strong drive has several gates per transistor of
its schematic (one per finger), and each is counted.

The layer numbers below are this kit's (TSMC 16 nm, as Innovus writes it with
the supervisor flow's map file). The metal and via numbers come from the via
cells in the GDS; the others from their shapes (fins are 10 nm lines, gates
16 nm lines one cell row tall). Another kit needs its own table.

Needs the Python packages klayout, numpy and Pillow
(pip3 install klayout numpy pillow).
"""
import json
import math
import os
import re
import sys

try:
    import klayout.db as db
    import numpy as np
    from PIL import Image
except ImportError as e:
    sys.exit(f"render_gds.py: {e.name} is missing (pip3 install klayout numpy pillow)")

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
GDS = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "hw/apr/results_tsmc16/dot8_block/dot8_block.gds")
OUT = sys.argv[2] if len(sys.argv) > 2 else os.path.join(ROOT, "report/generated")
REPORTS = os.path.join(os.path.dirname(GDS), "reports")

# --- The kit's layers -------------------------------------------------------------
NW, FIN, OD, PO, PODE, MD, V0 = (3, 0), (0, 0), (6, 0), (17, 0), (206, 28), (84, 0), (159, 0)
BOUNDARY = (108, 0)     # each cell's outline (its shapes reach past it, into the neighbours)
METAL = {1: (31, 0), 2: (32, 70), 3: (33, 70), 4: (34, 150), 5: (35, 245),
         6: (36, 240), 7: (37, 245), 8: (38, 240), 9: (39, 40), 10: (40, 40)}
VIA = {1: (51, 70), 2: (52, 70), 3: (53, 150), 4: (54, 240), 5: (55, 240),
       6: (56, 240), 7: (57, 240), 8: (58, 40), 9: (59, 40)}

# --- Colours (RGB 0..1) and how opaque each layer is -------------------------------
def rgb(h):
    return np.array([int(h[i:i + 2], 16) / 255.0 for i in (1, 3, 5)], dtype=np.float32)


DIE_SIZE = 2400                  # pixels across the die picture
DIE_BG = "#05060a"
DIE_STACK = [
    # (layers, colour, second colour or None, opacity, lit)  bottom first.
    # With a second colour the layer shades from one to the other across the
    # die, like the thin-film colours in a die photo.
    ([NW], "#0b1220", None, 0.90, False),
    ([OD], "#132e3a", None, 0.90, False),
    ([FIN], "#1d5664", None, 0.50, False),
    ([PO], "#702a3e", None, 0.55, False),
    ([METAL[1]], "#2a56bd", "#3a3ab8", 0.70, True),
    ([METAL[2]], "#11a0a2", "#1a7fc4", 0.66, True),
    ([METAL[3]], "#4a7ce0", "#8a58e0", 0.64, True),
    ([METAL[4]], "#22ad7a", "#7ab83a", 0.60, True),
    ([METAL[5]], "#9a6ae0", "#e066a8", 0.58, True),
    ([METAL[6]], "#d4785a", "#e0aa4a", 0.55, True),
    ([METAL[7], METAL[8]], "#8a6038", None, 0.35, True),
]
# the top two metals (the power rings and stripes) on top, lit like metal
DIE_TOP = ([METAL[9], METAL[10]], "#b9823f", "#e7c477", 0.78)

CELL_BG = "#0a0c12"
CELL_STACK = [
    # (layer, colour, opacity); "fins" are the fins inside the diffusion only
    ("od", "#1f6b4f", 0.90),
    ("fins", "#7fe0b0", 0.90),
    ("po", "#e0453a", 0.95),
    ("pode", "#5a2a2a", 0.90),
    ("m1", "#3d7fff", 0.35),
    ("m1_edge", "#9cc2ff", 0.90),
    ("v0", "#ffffff", 0.90),
]


def load():
    ly = db.Layout()
    ly.read(GDS)
    return ly, ly.top_cell()


def region(ly, top, layers, box=None):
    r = db.Region()
    for (l, d) in layers:
        li = ly.find_layer(l, d)
        if li is None:
            continue
        r += db.Region(top.begin_shapes_rec(li))
    if box is not None:
        r &= db.Region(box)
    r.merge()
    return r


def coverage(r, x0, y0, step, nx, ny):
    """Fraction of each pixel the region covers, exact (KLayout's rasterizer).
    Row 0 of the result is the top of the picture."""
    a = r.rasterize(db.Point(x0, y0), db.Vector(step, step), nx, ny)
    return np.flipud(np.asarray(a, dtype=np.float32) / float(step * step))


def blur(a, sigma):
    """Gaussian blur, separable, numpy only."""
    k = max(1, int(math.ceil(3 * sigma)))
    x = np.arange(-k, k + 1, dtype=np.float32)
    w = np.exp(-x * x / (2 * sigma * sigma))
    w /= w.sum()
    p = np.pad(a, k, mode="edge")
    p = sum(w[i] * p[i:i + a.shape[0], :] for i in range(2 * k + 1))      # down the columns
    return sum(w[i] * p[:, i:i + a.shape[1]] for i in range(2 * k + 1))  # along the rows


def bevel(cov, strength=0.9):
    """Shading for a metal: lit from the upper left, darker to the lower right."""
    gy, gx = np.gradient(cov)
    return np.clip(1.0 + strength * (-gx - gy), 0.45, 1.9)[..., None]


def sheen(nx, ny, period, phase):
    """0..1, a slow diagonal wave across the picture."""
    yy, xx = np.mgrid[0:ny, 0:nx] / float(nx)
    return 0.5 + 0.5 * np.sin(2 * np.pi * ((xx * 0.8 + yy * 0.6) / period) + phase)


def over(img, cov, colour, alpha):
    a = (cov * alpha)[..., None]
    return img * (1.0 - a) + np.clip(colour, 0, 1) * a


def render_die(ly, top, box):
    step = int(math.ceil(max(box.width(), box.height()) / DIE_SIZE))
    nx = int(math.ceil(box.width() / step))
    ny = int(math.ceil(box.height() / step))
    img = np.empty((ny, nx, 3), dtype=np.float32)
    img[:] = rgb(DIE_BG)
    for i, (layers, c1, c2, alpha, lit) in enumerate(DIE_STACK):
        cov = coverage(region(ly, top, layers), box.left, box.bottom, step, nx, ny)
        col = rgb(c1)[None, None, :]
        if c2:
            t = sheen(nx, ny, 1.1, 0.9 * i)[..., None]
            col = col * (1 - t) + rgb(c2)[None, None, :] * t
        if lit:
            col = col * bevel(cov)
        img = over(img, cov, col, alpha)
    layers, c1, c2, alpha = DIE_TOP
    cov = coverage(region(ly, top, layers), box.left, box.bottom, step, nx, ny)
    sigma = max(1.0, 0.05 / (step * ly.dbu))            # 50 nm of rounding on the edges
    t = sheen(nx, ny, 1.6, 1.3)[..., None]
    col = rgb(c1)[None, None, :] * (1 - t) + rgb(c2)[None, None, :] * t
    img = over(img, cov, col * bevel(blur(cov, sigma), 3.0 * sigma / 1.2), alpha)
    yy, xx = np.mgrid[0:ny, 0:nx] / float(nx)            # a soft highlight, upper left
    img *= (0.86 + 0.30 * np.exp(-((xx - 0.32) ** 2 + (yy - 0.28) ** 2) / 0.30))[..., None]
    return img


def edge(cov, width):
    """A line `width` pixels wide just outside the shapes."""
    m = cov > 0.5
    d = m.copy()
    for _ in range(width):
        d = d | np.roll(d, 1, 0) | np.roll(d, -1, 0) | np.roll(d, 1, 1) | np.roll(d, -1, 1)
    return (d & ~m).astype(np.float32)


def render_cells(ly, top, win):
    step = max(1, win.width() // 2400)
    nx, ny = win.width() // step, win.height() // step
    od = region(ly, top, [OD], win)
    L = {"od": od, "fins": region(ly, top, [FIN], win) & od, "po": region(ly, top, [PO], win),
         "pode": region(ly, top, [PODE], win), "m1": region(ly, top, [METAL[1]], win),
         "v0": region(ly, top, [V0], win)}
    cov = {k: coverage(v, win.left, win.bottom, step, nx, ny) for k, v in L.items()}
    cov["m1_edge"] = edge(cov["m1"], max(1, nx // 1200))
    img = np.empty((ny, nx, 3), dtype=np.float32)
    img[:] = rgb(CELL_BG)
    for name, colour, alpha in CELL_STACK:
        img = over(img, cov[name], rgb(colour)[None, None, :], alpha)
    return img


def to_png(img, path):
    Image.fromarray((np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8), "RGB").save(path, optimize=True)


# --- Counting --------------------------------------------------------------------

_outline = {}


def outline(ly, inst):
    """The cell's outline (its boundary layer) where it sits in the block."""
    ci = inst.cell_index
    if ci not in _outline:
        li = ly.find_layer(*BOUNDARY)
        r = db.Region(ly.cell(ci).begin_shapes_rec(li)) if li is not None else db.Region()
        _outline[ci] = r.bbox() if not r.is_empty() else ly.cell(ci).bbox()
    return _outline[ci].transformed(inst.trans)


def kind(name):
    if name.startswith(("FILL", "GFILL")):
        return "filler"
    if name.startswith(("DCAP", "GDCAP")):
        return "decap"
    if name.startswith(("TAPCELL", "BOUNDARY")):
        return "tap"
    if re.search(r"BWP16P90(LVT|ULVT)?$", name):
        return "logic"
    return "other"


def is_flop(name):
    return re.match(r"(SDF|DF|EDF|SEDF)", name) is not None


def is_adder(name):
    """Full and half adders and XOR/XNOR gates: the multipliers and the adder tree."""
    return re.match(r"(FA|HA|XOR|XNR)", name) is not None


def count(ly, top):
    od, po, pode = (ly.find_layer(*x) for x in (OD, PO, PODE))
    per_cell = {}
    n = {"logic": 0, "filler": 0, "decap": 0, "tap": 0}
    area = dict.fromkeys(n, 0.0)
    transistors = 0
    flops = 0
    for inst in top.each_inst():
        name = inst.cell.name
        k = kind(name)
        if k not in n:
            continue
        m = inst.size() if inst.is_regular_array() else 1
        n[k] += m
        area[k] += m * outline(ly, inst).area() * ly.dbu * ly.dbu
        if k != "logic":
            continue
        if inst.cell_index not in per_cell:
            c = ly.cell(inst.cell_index)
            gates = (db.Region(c.begin_shapes_rec(od)) & db.Region(c.begin_shapes_rec(po))).merged().count()
            dummies = db.Region(c.begin_shapes_rec(pode)).merged().count()
            per_cell[inst.cell_index] = gates - dummies
        transistors += m * per_cell[inst.cell_index]
        if is_flop(name):
            flops += m
    return n, area, transistors, flops


def marks(ly, top, box):
    """The close-up window (one cell row around the full adder nearest the
    centre) and the boxes that hold the middle 90% of the flip-flops and of
    the adder cells, in um from the lower-left corner of the block."""
    dbu = ly.dbu
    c = box.center()
    best = None
    for inst in top.each_inst():
        name = inst.cell.name
        if kind(name) != "logic":
            continue
        b = outline(ly, inst)
        d = (b.center().x - c.x) ** 2 + (b.center().y - c.y) ** 2
        rank = 0 if name.startswith("FA1D1") else 1               # a full adder if there is one
        if best is None or (rank, d) < best[0]:
            best = ((rank, d), b, name)
    _, fb, fname = best
    # the cell, 0.48 um either side, and a sixth of a row above and below (the power rails)
    px, py = int(round(0.48 / dbu)), fb.height() // 6
    win = db.Box(fb.left - px, fb.bottom - py, fb.right + px, fb.top + py)

    def um(b):
        return {"x0": round((b.left - box.left) * dbu, 4), "y0": round((b.bottom - box.bottom) * dbu, 4),
                "w": round(b.width() * dbu, 4), "h": round(b.height() * dbu, 4)}

    def middle(test):
        xs, ys = [], []
        for inst in top.each_inst():
            if kind(inst.cell.name) == "logic" and test(inst.cell.name):
                p = inst.bbox().center()
                xs.append(p.x)
                ys.append(p.y)
        if not xs:
            return None
        x0, x1 = np.percentile(xs, [5, 95])
        y0, y1 = np.percentile(ys, [5, 95])
        return um(db.Box(int(x0), int(y0), int(x1), int(y1)))

    m = {"die_w_um": round(box.width() * dbu, 4), "die_h_um": round(box.height() * dbu, 4),
         "zoom": um(win), "zoom_cell": dict(um(fb), name=fname),
         "flops": middle(is_flop), "adders": middle(is_adder)}
    return m, win


def from_reports():
    """Timing, DRC and area from the place-and-route reports next to the GDS."""
    out = {}

    def read(name):
        p = os.path.join(REPORTS, name)
        return open(p, errors="replace").read() if os.path.exists(p) else ""

    m = re.search(r"Slack Time\s+(-?[\d.]+)", read("dot8_block_full_setup_timing.rpt"))
    if m:
        out["setup_slack_ps"] = round(float(m.group(1)) * 1000)
    m = re.search(r"Slack Time\s+(-?[\d.]+)", read("dot8_block_full_hold_timing.rpt"))
    if m:
        out["hold_slack_ps"] = round(float(m.group(1)) * 1000)
    m = re.search(r"Total Violations\s*:\s*(\d+)", read("dot8_block_drc.rpt"))
    out["drc_violations"] = int(m.group(1)) if m else 0
    m = re.search(r"Cells=\s*(\d+)\s+Area=\s*([\d.]+)", read("dot8_block_gateCount.rpt"))
    if m:
        out["cell_area_um2"] = float(m.group(2))
    m = re.search(r"^Buffers\s+(\d+)", read("optimization_and_other_reports/post_ccopt.rpt"), re.M)
    n = re.search(r"^Inverters\s+(\d+)", read("optimization_and_other_reports/post_ccopt.rpt"), re.M)
    if m and n:
        out["clock_tree_cells"] = int(m.group(1)) + int(n.group(1))
    return out


def main():
    if not os.path.exists(GDS):
        sys.exit(f"render_gds.py: {GDS} not found; run make apr first")
    os.makedirs(OUT, exist_ok=True)
    ly, top = load()
    box = top.bbox()
    dbu = ly.dbu
    w_um, h_um = box.width() * dbu, box.height() * dbu

    to_png(render_die(ly, top, box), os.path.join(OUT, "layout_die.png"))
    m, win = marks(ly, top, box)
    to_png(render_cells(ly, top, win), os.path.join(OUT, "layout_cells.png"))
    json.dump(m, open(os.path.join(OUT, "layout_marks.json"), "w"), indent=1)

    n, area, transistors, flops = count(ly, top)
    stats = {"die_w_um": round(w_um, 3), "die_h_um": round(h_um, 3), "die_area_um2": round(w_um * h_um, 1),
             "metal_layers": len(METAL), "logic_cells": n["logic"], "filler_cells": n["filler"],
             "decap_cells": n["decap"], "tap_cells": n["tap"], "flip_flops": flops, "transistors": transistors,
             "logic_area_um2": round(area["logic"], 1),
             "filler_decap_tap_area_um2": round(area["filler"] + area["decap"] + area["tap"], 1)}
    stats.update(from_reports())
    json.dump(stats, open(os.path.join(OUT, "layout_stats.json"), "w"), indent=1)
    print("render_gds.py: wrote layout_die.png, layout_cells.png, layout_marks.json, layout_stats.json in",
          os.path.relpath(OUT, ROOT))
    print("render_gds.py:", stats)


if __name__ == "__main__":
    main()
