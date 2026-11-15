#!/usr/bin/env python3
"""Makes slides/rocket-dot8.pptx, the final presentation, on the ISSCC 2025
slide template, from a results folder and the finished layout.

    python3 slides/build.py            uses results/ (what "make" wrote)
    python3 slides/build.py <folder>   uses another results folder

report/build.sh runs this last, so one command makes the PDF, the .docx and
the .pptx. The deck opens in PowerPoint, Keynote and Google Slides (File >
Import slides).

Every number on the slides comes from the results folder, sw/mnist_net.h,
the layout (report/generated/layout_stats.json and layout_marks.json, which
hw/apr/render_gds.py writes from the GDS, with its picture) and the waveforms
(report/generated/waves.json and slide_waves.png, from tools/waves.py). The charts are
drawn here, in the style of the ISSCC talks: Arial, black axes, gray for
Rocket and blue for Rocket + dot8. They go into report/generated/ as
slide_*.png. The diagrams, the tables and the labels are PowerPoint shapes, so
they can be edited in the deck.

The look follows the template: its titles (bold Arial), its square bullets
(bold first level, plain second), black text, and pure blue (0000FF) for the
numbers that matter. The template's own slides (the ISSCC instructions) are
dropped, and so is its footer title; the left footer names the course. The
speaker notes are in Comic Sans, 14 pt, and short: the slides carry the facts.

Needs the Python packages python-pptx and matplotlib
(pip3 install python-pptx matplotlib).
"""
import csv
import json
import math
import os
import re
import sys

try:
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    from matplotlib.transforms import blended_transform_factory
    from PIL import Image
    from pptx import Presentation
    from pptx.dml.color import RGBColor
    from pptx.enum.shapes import MSO_CONNECTOR, MSO_SHAPE
    from pptx.enum.text import MSO_ANCHOR, PP_ALIGN
    from pptx.oxml.ns import qn
    from pptx.util import Inches, Pt
    from lxml import etree
except ImportError as e:
    sys.exit(f"build.py: the Python package {e.name} is missing (pip3 install python-pptx matplotlib)")

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
RES = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "results")
GEN = os.path.join(ROOT, "report", "generated")
TEMPLATE = os.path.join(HERE, "ISSCC2025-SlideTemplate.pptx")
OUT = os.path.join(HERE, "rocket-dot8.pptx")

for f in ("layout_die.png", "layout_stats.json", "layout_marks.json"):
    if not os.path.exists(os.path.join(GEN, f)):
        sys.exit(f"build.py: report/generated/{f} is missing; run python3 hw/apr/render_gds.py first")
for f in ("slide_waves.png", "waves.json"):
    if not os.path.exists(os.path.join(GEN, f)):
        sys.exit(f"build.py: report/generated/{f} is missing; run python3 tools/waves.py first")

# --- The numbers (the same reading as report/figures.py) -----------------------


def read(name):
    with open(os.path.join(RES, name + ".csv")) as fh:
        return {(r["kernel"], r["shape"]): r for r in csv.DictReader(fh)}


B, A = read("rocket-baseline"), read("rocket")
BD, AD = read("rocket-baseline-latency40"), read("rocket-latency40")
K = {"dotS": ("dot", "n=64"), "dotM": ("dot", "n=512"), "dotL": ("dot", "n=4096"),
     "gemvS": ("gemv", "64x64"), "gemvL": ("gemv", "128x784"),
     "gemmS": ("gemm", "16x16x16"), "gemmL": ("gemm", "32x32x64"),
     "convS": ("conv3x3", "10x10x8 f8"), "convL": ("conv3x3", "10x10x16 f16"),
     "firS": ("fir", "256 out 16 taps"), "firL": ("fir", "256 out 64 taps"),
     "l1": ("mlp", "layer1 784->128"), "net": ("mlp", "784-128-10")}

# The twelve benchmarks on the charts, by family: (family, [(key, size label)])
FAMILIES = [("Dot\nproduct", [("dotS", "64"), ("dotM", "512"), ("dotL", "4,096")]),
            ("Matrix ×\nvector", [("gemvS", "64×64"), ("gemvL", "128×784")]),
            ("Matrix ×\nmatrix", [("gemmS", "16×16\n×16"), ("gemmL", "32×32\n×64")]),
            ("3×3\nconvolution", [("convS", "8 ch"), ("convL", "16 ch")]),
            ("FIR\nfilter", [("firS", "16 taps"), ("firL", "64 taps")]),
            ("Digit\nnetwork", [("net", "1 image")])]
BENCH = [k for _, items in FAMILIES for k, _ in items]


def bc(k, d=False): return int((BD if d else B)[K[k]]["base_cycles"])
def ac(k, d=False): return int((AD if d else A)[K[k]]["dot8_cycles"])
def bi(k): return int(B[K[k]]["base_instret"])
def ai(k): return int(A[K[k]]["dot8_instret"])
def macs(k): return int(B[K[k]]["macs"])
def sp(k, d=False): return bc(k, d) / ac(k, d)
def n(x): return "{:,}".format(x)
def x1(v): return "%.1f×" % v
def geomean(vs): return math.exp(sum(math.log(v) for v in vs) / len(vs))


for (b, a) in ((B, A), (BD, AD)):
    for key in b:
        assert a[key]["check"] == "PASS", key
        assert b[key]["base_cycles"] == a[key]["base_cycles"], ("plain differs", key)

hdr = open(os.path.join(ROOT, "sw", "mnist_net.h")).read()
m = re.search(r"integer network (\d+) of (\d+) \(([\d.]+)%\)", hdr)
acc_total, acc_pct = int(m.group(2)), m.group(3)
pixels = [int(v) for v in re.search(r"mnist_images\[[^\]]*\][^=]*=\s*\{(.*?)\};", hdr, re.S).group(1).split(",")
          if v.strip()][:784]
digit = int(re.search(r"mnist_labels\[MNIST_N_IMAGES\] = \{\s*([\d, ]+)", hdr).group(1).split(",")[0])
answer = int(re.search(r"mnist_expected\[MNIST_N_IMAGES\] = \{\s*([\d, ]+)", hdr).group(1).split(",")[0])
compiler = re.search(r"Benchmark program compiled with (.+?)\.\s*$", open(os.path.join(RES, "summary.md")).read(), re.M).group(1)

ir = bi("dotL") / ai("dotL")                             # fewer instructions
cr = (bc("dotL") / bi("dotL")) / (ac("dotL") / ai("dotL"))   # fewer cycles per instruction
plain8, now8 = bc("dotL") / 512, ac("dotL") / 512        # cycles per 8 MACs
short_sp = [sp(k) for k in ("gemmS", "convS", "firS")]
sps = [sp(k) for k in BENCH]
gm, gm_d = geomean(sps), geomean([sp(k, True) for k in BENCH])
cpm_b = [bc(k) / macs(k) for k in BENCH]                 # cycles per multiply-accumulate
cpm_a = [ac(k) / macs(k) for k in BENCH]

LS = json.load(open(os.path.join(GEN, "layout_stats.json")))
WV = json.load(open(os.path.join(GEN, "waves.json")))          # one dot product, cycle by cycle
LM = json.load(open(os.path.join(GEN, "layout_marks.json")))
um2 = "µm²"

# --- Look: the template's Arial and black, plus pure blue and gray -------------
BLACK = RGBColor(0, 0, 0)
WHITE = RGBColor(0xFF, 0xFF, 0xFF)
BLUE = RGBColor(0x00, 0x00, 0xFF)
GRAY = RGBColor(0xA6, 0xA6, 0xA6)
LIGHT = RGBColor(0xD9, 0xD9, 0xD9)
C_BLUE, C_GRAY, C_PALE = "#0000FF", "#A6A6A6", "#9999FF"  # the same colours in the charts
FONT = "Arial"
NOTES_FONT, NOTES_SIZE = "Comic Sans MS", 14
W, H = 13.333, 7.5

prs = Presentation(TEMPLATE)
LAYOUT = {l.name: l for l in prs.slide_layouts}
L_TITLE, L_CONTENT, L_PLAIN = LAYOUT["Title Slide"], LAYOUT["Custom Layout"], LAYOUT["1_Custom Layout"]

sldIdLst = prs.slides._sldIdLst                          # drop the template's own slides
for sldId in list(sldIdLst):
    prs.part.drop_rel(sldId.rId)
    sldIdLst.remove(sldId)

TOTAL = 16
for shape in list(prs.slide_master.shapes):              # the footer
    if not shape.has_text_frame:
        continue
    t = shape.text_frame.text
    if t.startswith("Paper Number"):                     # the footer title: removed
        shape._element.getparent().remove(shape._element)
    elif "IEEE" in t:                                    # left: the course
        ps = shape.text_frame.paragraphs
        ps[0].runs[0].text = "EECS 573, Fall 2026"
        for r in ps[0].runs[1:]:
            r.text = ""
        if len(ps) > 1:
            ps[1].runs[0].text = "University of Michigan"
            for r in ps[1].runs[1:]:
                r.text = ""
    elif "number of slides" in t:                        # right: "of 13 3"
        for p in shape.text_frame.paragraphs:
            for r in p.runs:
                r.text = r.text.replace("number of slides", str(TOTAL))

# --- Charts (matplotlib), drawn at the size they appear on the slide ----------------

plt.rcParams.update({
    "font.family": "sans-serif", "font.sans-serif": ["Arial", "Liberation Sans", "Helvetica", "DejaVu Sans"],
    "font.size": 18, "font.weight": "bold", "axes.labelweight": "bold", "axes.titleweight": "bold",
    "axes.linewidth": 1.2, "xtick.direction": "in", "ytick.direction": "in",
    "xtick.major.width": 1.2, "ytick.major.width": 1.2, "ytick.right": True,
    "legend.frameon": True, "legend.edgecolor": "black", "legend.fancybox": False,
    "legend.framealpha": 1.0, "savefig.dpi": 220, "mathtext.default": "regular",
})


def bench_axes(w, h, extra=()):
    """Axes with one slot per benchmark, a gap between families, the size under
    each slot and the family under each group. extra: more (family, label)
    slots after the twelve benchmarks. Returns (fig, ax, x of each slot)."""
    fig, ax = plt.subplots(figsize=(w, h))
    xs, groups, x = [], [], 0.0
    for fam, items in FAMILIES + [(f, [(None, lab)]) for f, lab in extra]:
        x0 = x
        for _ in items:
            xs.append(x)
            x += 1.0
        groups.append((fam, x0, x - 1.0))
        x += 0.45
    labels = [lab for _, items in FAMILIES for _, lab in items] + [lab for _, lab in extra]
    ax.set_xticks(xs)
    ax.set_xticklabels(labels, fontsize=13, linespacing=0.95)
    ax.tick_params(axis="x", length=0, pad=6)
    tr = blended_transform_factory(ax.transData, ax.transAxes)
    for fam, a, b in groups:
        ax.plot([a - 0.4, b + 0.4], [-0.155, -0.155], color="black", lw=1.0, transform=tr, clip_on=False)
        ax.text((a + b) / 2, -0.18, fam, transform=tr, ha="center", va="top", fontsize=15, linespacing=0.95)
    ax.set_xlim(xs[0] - 0.6, xs[-1] + 0.6)
    return fig, ax, xs


def chart_cycles(path, w, h):
    """Cycles per multiply-accumulate, before (gray) and after (blue)."""
    fig, ax, xs = bench_axes(w, h)
    bw = 0.38
    for j, (vs, col, lab, tc) in enumerate(((cpm_b, C_GRAY, "Rocket", "black"),
                                            (cpm_a, C_BLUE, "Rocket + dot8", C_BLUE))):
        px = [x + (j - 0.5) * bw for x in xs]
        ax.bar(px, vs, bw * 0.92, color=col, edgecolor="black", linewidth=1.0, label=lab)
        for x, v in zip(px, vs):
            ax.text(x, v + 0.2, "%.1f" % v, ha="center", va="bottom", fontsize=12, color=tc)
    ax.set_ylabel("Cycles per MAC")
    ax.set_ylim(0, 16)
    ax.legend(loc="lower right", ncol=2, fontsize=15, bbox_to_anchor=(1.0, 1.01), borderaxespad=0)
    fig.subplots_adjust(left=0.07, right=0.99, top=0.88, bottom=0.27)
    fig.savefig(path)
    plt.close(fig)


def chart_speedup(path, w, h):
    """Speedup of every benchmark at both memory delays, with the geometric mean."""
    fig, ax, xs = bench_axes(w, h, extra=[("Geo.\nmean", "all 12")])
    bw = 0.42
    for j, (d, col, lab, tc) in enumerate(((False, C_BLUE, "Memory: no added delay", C_BLUE),
                                           (True, C_PALE, "Memory: +40 cycles per request", "black"))):
        vs = [sp(k, d) for k in BENCH] + [gm_d if d else gm]
        px = [x + (j - 0.5) * bw for x in xs]
        ax.bar(px, vs, bw * 0.92, color=col, edgecolor="black", linewidth=1.0, label=lab)
        for x, v in zip(px, vs):
            ax.text(x, v + 0.15, "%.1f" % v, ha="center", va="bottom", fontsize=11, color=tc)
    ax.axhline(1.0, color="black", lw=1.2, ls=(0, (5, 4)), label="Rocket = 1×")
    ax.set_ylabel("Speedup (×)")
    ax.set_ylim(0, 14)
    ax.legend(loc="lower right", ncol=3, fontsize=15, bbox_to_anchor=(1.0, 1.01), borderaxespad=0)
    fig.subplots_adjust(left=0.07, right=0.99, top=0.88, bottom=0.27)
    fig.savefig(path)
    plt.close(fig)


def digit_png(path):
    im = Image.new("L", (28, 28))
    im.putdata([255 - 2 * v for v in pixels])            # dark digit on white
    im.resize((560, 560), Image.NEAREST).save(path)


CHART_W, CHART_H = 11.9, 4.45
chart_cycles(os.path.join(GEN, "slide_cycles.png"), CHART_W, CHART_H)
chart_speedup(os.path.join(GEN, "slide_speedup.png"), CHART_W, CHART_H)
digit_png(os.path.join(GEN, "slide_digit.png"))

# --- Helpers --------------------------------------------------------------------


def runs(p, text, size=None, bold=None, color=None):
    """Adds text to paragraph p; [[...]] marks a blue run, _{...} a subscript."""
    for part in re.split(r"(\[\[.*?\]\]|_\{.*?\})", text):
        if not part:
            continue
        r = p.add_run()
        blue = part.startswith("[[")
        sub = part.startswith("_{")
        r.text = part[2:-2] if blue else part[2:-1] if sub else part
        r.font.name = FONT
        if size is not None:
            r.font.size = Pt(size)
        if bold is not None:
            r.font.bold = bold
        if blue:
            r.font.color.rgb = BLUE
        elif color is not None:
            r.font.color.rgb = color
        if sub:
            r.font._rPr.set("baseline", "-25000")


def autofit(tf, scale):
    body = tf._txBody.find(qn("a:bodyPr"))
    for child in list(body):
        if child.tag in (qn("a:normAutofit"), qn("a:spAutoFit"), qn("a:noAutofit")):
            body.remove(child)
    etree.SubElement(body, qn("a:normAutofit"), fontScale=str(scale))


def title(s, text, box=None):
    ph = s.shapes.title
    if box:
        ph.left, ph.top, ph.width, ph.height = (Inches(v) for v in box)
    p = ph.text_frame.paragraphs[0]
    runs(p, text)
    autofit(ph.text_frame, 90000)                        # as in the ISSCC talks


def placeholder(s, idx):
    for ph in s.placeholders:
        if ph.placeholder_format.idx == idx:
            return ph
    return None


def drop(s, idx):
    ph = placeholder(s, idx)
    if ph is not None:
        ph._element.getparent().remove(ph._element)


def bullets(s, items, box=None, size=28, sub=24, gap=12):
    """The layout's bullets (square, bold) and its second level (round, plain).
    items: strings, or (string, 1) for the second level. A blank line of `gap`
    points goes before each first-level bullet but the first."""
    ph = placeholder(s, 10)
    if box:
        ph.left, ph.top, ph.width, ph.height = (Inches(v) for v in box)
    tf = ph.text_frame
    tf.word_wrap = True
    first = True
    for it in items:
        text, level = (it, 0) if isinstance(it, str) else it
        if level == 0 and not first and gap:
            p = tf.add_paragraph()
            pPr = p._p.get_or_add_pPr()
            pPr.set("marL", "0")
            pPr.set("indent", "0")
            etree.SubElement(pPr, qn("a:buNone"))
            etree.SubElement(p._p, qn("a:endParaRPr"), lang="en-US", sz=str(gap * 100))
        p = tf.paragraphs[0] if first else tf.add_paragraph()
        first = False
        p.level = level
        runs(p, text, size if level == 0 else sub)


def text(s, x, y, w, h, paras, size=20, bold=False, color=BLACK, align=PP_ALIGN.CENTER,
         anchor=MSO_ANCHOR.MIDDLE, rotate=None, fill=None):
    """A text box; paras is a string or a list of strings (one per paragraph)."""
    tb = s.shapes.add_textbox(Inches(x), Inches(y), Inches(w), Inches(h))
    tf = tb.text_frame
    tf.word_wrap = True
    tf.vertical_anchor = anchor
    tf.margin_left = tf.margin_right = Inches(0.04)
    tf.margin_top = tf.margin_bottom = Inches(0.02)
    for i, para in enumerate([paras] if isinstance(paras, str) else paras):
        p = tf.paragraphs[0] if i == 0 else tf.add_paragraph()
        p.alignment = align
        runs(p, para, size, bold, color)
    if rotate is not None:
        tb.rotation = rotate
    if fill is not None:
        tb.fill.solid()
        tb.fill.fore_color.rgb = fill
    return tb


def plain(shp):
    """No theme style: no shadow, in every program (LibreOffice ignores an empty effect list)."""
    st = shp._element.find(qn("p:style"))
    if st is not None:
        shp._element.remove(st)


def shape(s, kind, x, y, w, h, fill=None, line=BLACK, width=1.5, dash=False, alpha=None):
    shp = s.shapes.add_shape(kind, Inches(x), Inches(y), Inches(w), Inches(h))
    if fill is None:
        shp.fill.background()
    else:
        shp.fill.solid()
        shp.fill.fore_color.rgb = fill
        if alpha is not None:
            clr = shp.fill._xPr.find(qn("a:solidFill"))[0]
            etree.SubElement(clr, qn("a:alpha"), val=str(int(alpha * 100000)))
    if line is None:
        shp.line.fill.background()
    else:
        shp.line.color.rgb = line
        shp.line.width = Pt(width)
        if dash:
            ln = shp.line._get_or_add_ln()
            etree.SubElement(ln, qn("a:prstDash"), val="dash")
    plain(shp)
    return shp


def box(s, x, y, w, h, label=None, size=20, bold=True, fill=None, line=BLACK, width=1.5, color=BLACK, **kw):
    shp = shape(s, MSO_SHAPE.RECTANGLE, x, y, w, h, fill, line, width, **kw)
    if label is not None:
        tf = shp.text_frame
        tf.margin_left = tf.margin_right = Inches(0.03)
        tf.vertical_anchor = MSO_ANCHOR.MIDDLE
        lines = label.split("\n")
        for i, t in enumerate(lines):
            p = tf.paragraphs[0] if i == 0 else tf.add_paragraph()
            p.alignment = PP_ALIGN.CENTER
            runs(p, t, size, bold, color)
    return shp


def line(s, x1, y1, x2, y2, color=BLACK, width=1.5, head=False, tail=False):
    c = s.shapes.add_connector(MSO_CONNECTOR.STRAIGHT, Inches(x1), Inches(y1), Inches(x2), Inches(y2))
    c.line.color.rgb = color
    c.line.width = Pt(width)
    ln = c.line._get_or_add_ln()
    if tail:
        etree.SubElement(ln, qn("a:headEnd"), type="triangle", w="med", len="med")
    if head:
        etree.SubElement(ln, qn("a:tailEnd"), type="triangle", w="med", len="med")
    plain(c)
    return c


def picture(s, name, x, y, w=None, h=None):
    kw = {}
    if w is not None:
        kw["width"] = Inches(w)
    if h is not None:
        kw["height"] = Inches(h)
    return s.shapes.add_picture(os.path.join(GEN, name), Inches(x), Inches(y), **kw)


def table(s, rows, x, y, col_w, row_h, size=20, head_col=True, head_row=False, blue_col=None, bold_body=True):
    """Black borders, bold text, a gray first column (and/or first row)."""
    nr, nc = len(rows), len(rows[0])
    gt = s.shapes.add_table(nr, nc, Inches(x), Inches(y), Inches(sum(col_w)), Inches(row_h * nr))
    t = gt.table
    t.first_row = t.horz_banding = False
    for j, cw in enumerate(col_w):
        t.columns[j].width = Inches(cw)
    for i, row in enumerate(rows):
        t.rows[i].height = Inches(row_h)
        for j, val in enumerate(row):
            cell = t.cell(i, j)
            cell.margin_left = cell.margin_right = Inches(0.08)
            cell.margin_top = cell.margin_bottom = Inches(0.02)
            cell.vertical_anchor = MSO_ANCHOR.MIDDLE
            p = cell.text_frame.paragraphs[0]
            p.alignment = PP_ALIGN.CENTER
            gray = (head_col and j == 0) or (head_row and i == 0)
            runs(p, str(val), size, bold_body or gray, BLUE if (blue_col == j and i > 0) else BLACK)
            tcPr = cell._tc.get_or_add_tcPr()
            for child in list(tcPr):
                tcPr.remove(child)
            for side in ("a:lnL", "a:lnR", "a:lnT", "a:lnB"):
                ln = etree.SubElement(tcPr, qn(side), w=str(Pt(1.5)), cap="flat", cmpd="sng", algn="ctr")
                sf = etree.SubElement(ln, qn("a:solidFill"))
                etree.SubElement(sf, qn("a:srgbClr"), val="000000")
            sf = etree.SubElement(tcPr, qn("a:solidFill"))
            etree.SubElement(sf, qn("a:srgbClr"), val="D9D9D9" if gray else "FFFFFF")
    return gt


def notes(s, body):
    tf = s.notes_slide.notes_text_frame
    tf.text = body
    for p in tf.paragraphs:
        for r in p.runs:
            r.font.name = NOTES_FONT
            r.font.size = Pt(NOTES_SIZE)


def subtitle(s, line_text):
    """The one-line description under a title (20 pt, plain, left)."""
    text(s, 0.92, 1.3, 11.5, 0.45, line_text, 20, False, align=PP_ALIGN.LEFT)


# ============================================================================
# 1  Title
s = prs.slides.add_slide(L_TITLE)
runs(s.shapes.title.text_frame.paragraphs[0],
     "Accelerating Neural-Network Inference with a Custom Coprocessor on the RISC-V Rocket Core", 32)
sub = placeholder(s, 1).text_frame
runs(sub.paragraphs[0], "Benjamin Datsko, Angela Li, Jordan Jones, Tzu-Hsuan Lee, Wei-Tung Lai", 20)
sub.add_paragraph()
runs(sub.add_paragraph(), "EECS 573 FA26: University of Michigan, Ann Arbor, MI", 20)
drop(s, 10)
notes(s, "We added a small coprocessor, dot8, to the RISC-V Rocket core. One new instruction does eight 8-bit "
         "multiply-accumulates. We measured the speedup on Rocket's own Verilog, cycle by cycle, and took the "
         "coprocessor through place and route in TSMC 16 nanometer.")

# 2  Background
s = prs.slides.add_slide(L_CONTENT)
title(s, "Background")
bullets(s, ["Rocket: an open-source RISC-V core",
            ("In-order, 5 stages, 16 KB caches, no vector instructions", 1),
            "RoCC: Rocket's coprocessor port",
            ("Custom instructions: two registers in, one result back", 1),
            "Quantized neural networks",
            ("Weights and inputs stored as 8-bit integers", 1)],
        box=(0.92, 1.35, 11.5, 5.4))
notes(s, "Rocket is the in-order RISC-V core from Berkeley's rocket-chip. It multiplies one pair of numbers per "
         "instruction. RoCC is its standard port for a coprocessor: the core sends a custom instruction and two "
         "register values, and the coprocessor can send one result back. Small devices run quantized networks, "
         "with 8-bit weights and inputs.")

# 3  Motivation
s = prs.slides.add_slide(L_CONTENT)
title(s, "Motivation")
subtitle(s, "Instructions in the loop for 8 multiply-accumulates")
# One bar per core, one segment per kind of instruction, to the same scale.
# The kinds keep their colours in both bars; blue is the arithmetic.
KINDS = [("loads", RGBColor(0x40, 0x40, 0x40), WHITE), ("math", BLUE, WHITE),
         ("address steps", GRAY, BLACK), ("branches", LIGHT, BLACK)]
BX, BW, BH = 3.6, 8.2, 0.8
per = BW / 56
for (y, label, counts, names, total) in (
        (1.95, "Rocket", (16, 16, 16, 8), ("16\nloads", "8 mul +\n8 add", "16 address\nsteps", "8\nbranches"), "56"),
        (3.1, "Rocket + dot8", (2, 1, 2, 1), None, "[[6]]")):
    text(s, 0.92, y, 2.6, BH, label, 24, True, align=PP_ALIGN.LEFT)
    x = BX
    for k, ((_, fill, tc), c) in enumerate(zip(KINDS, counts)):
        box(s, x, y, c * per, BH, names[k] if names else None, 16, True, fill=fill, line=WHITE, width=1.5,
            color=tc)
        x += c * per
    text(s, x + 0.1, y, 0.8, BH, total, 28, True, align=PP_ALIGN.LEFT)
text(s, BX + 6 * per + 0.75, 3.1, 7.0, BH, "2 loads, [[1 dot8]], 2 address steps, 1 branch", 20, False,
     align=PP_ALIGN.LEFT)
bullets(s, ["Inference is mostly 8-bit multiply-accumulates (MACs)",
            (f"Digit network: {n(macs('net'))} MACs per image", 1),
            "One 64-bit register holds eight 8-bit numbers",
            ("One instruction can do eight MACs", 1)],
        box=(0.92, 4.4, 11.5, 2.3), size=24, sub=20, gap=8)
notes(s, "Compiled C spends 7 instructions on each multiply-accumulate: two loads, a multiply, an add, two address "
         "steps and the loop branch, so 56 for eight of them. dot8 shrinks every kind: two 64-bit loads, one dot8 "
         "instruction for all the math, two address steps and one branch.")

# 4  dot8 inside the core
s = prs.slides.add_slide(L_PLAIN)
title(s, "Solution: dot8 Inside the Rocket Core")
box(s, 0.6, 1.4, 5.85, 5.05, width=2.25)                 # the Rocket tile and its parts
text(s, 0.7, 1.45, 3.0, 0.45, "Rocket tile", 20, True, align=PP_ALIGN.LEFT)
for (x, y, w, h, lab) in ((0.85, 1.95, 1.75, 1.0, "I-cache\n16 KB"), (2.75, 1.95, 1.85, 1.0, "Fetch +\nbranch prediction"),
                          (4.75, 1.95, 1.5, 1.0, "Page table\nwalker"),
                          (0.85, 3.25, 3.55, 1.4, "Integer pipeline\n+ multiply / divide"),
                          (0.85, 4.95, 1.75, 1.25, "D-cache\n16 KB"), (2.75, 4.95, 1.85, 1.25, "FPU"),
                          (4.75, 4.95, 1.5, 1.25, "Bus to\nmemory")):
    box(s, x, y, w, h, lab, 18, fill=LIGHT)
DX, DY, DW, DH = 5.2, 3.45, 1.05, 1.0                    # dot8, on the pipeline's coprocessor port
L = 4.3                                                  # dot8's real layout, zoomed in
LX, LY = 7.2, 1.45
line(s, DX + DW, DY, LX, LY, GRAY, 1.25)
line(s, DX + DW, DY + DH, LX, LY + L, GRAY, 1.25)
box(s, DX, DY, DW, DH, "dot8", 18, fill=BLUE, line=None, color=WHITE)
line(s, 4.4, DY + DH / 2, DX, DY + DH / 2, head=True, tail=True)
text(s, 4.35, DY + DH / 2 - 0.42, 0.9, 0.38, "RoCC", 14, True)
text(s, 0.6, 6.5, 5.85, 0.4, "Rocket's source unchanged: dot8 plugs into its coprocessor port", 14, False)
picture(s, "layout_die.png", LX, LY, w=L, h=L)
line(s, LX + L + 0.25, LY, LX + L + 0.25, LY + L, head=True, tail=True)
text(s, LX + L + 0.25 - 1.0, LY + L / 2 - 0.2, 2.0, 0.4, "%.2f µm" % LS["die_h_um"], 18, True, rotate=270, fill=WHITE)
line(s, LX, LY + L + 0.25, LX + L, LY + L + 0.25, head=True, tail=True)
text(s, LX + L / 2 - 0.85, LY + L + 0.05, 1.7, 0.4, "%.2f µm" % LS["die_w_um"], 18, True, fill=WHITE)
text(s, LX - 0.3, LY + L + 0.48, L + 0.6, 0.75,
     ["dot8 in TSMC 16 nm", f"[[{LS['die_area_um2']:,.0f} {um2}]], {n(LS['transistors'])} transistors"], 18, True)
notes(s, "Rocket's parts on the left, and where dot8 goes: on the integer pipeline's coprocessor port, inside the "
         "same tile. On the right is our finished TSMC 16 nanometer layout of dot8: 59 microns on a side. The change "
         "to the processor is one block in the RTL; nothing in Rocket's source changes.")

# 5  Architecture
s = prs.slides.add_slide(L_PLAIN)
title(s, "Solution: dot8 Architecture")
box(s, 0.6, 1.85, 2.4, 3.65, "Rocket\nCore", 28, fill=LIGHT)
box(s, 4.9, 1.35, 7.95, 4.7, width=2.25)
text(s, 5.0, 1.4, 1.6, 0.5, "dot8", 28, True, align=PP_ALIGN.LEFT)
CW, CH, cx0 = 0.72, 0.5, 5.55
yw, yx = 2.05, 2.95
for i in range(8):
    x = cx0 + i * CW
    box(s, x, yw, CW, CH, f"w_{{{i}}}", 22, False)
    text(s, x, yw + CH, CW, yx - yw - CH, "×", 22, True)
    box(s, x, yx, CW, CH, f"x_{{{i}}}", 22, False)
    line(s, x + CW / 2, yx + CH, x + CW / 2, 3.8, head=True)
text(s, cx0 + 8 * CW + 0.1, yw, 1.1, CH, "rs1", 22, True, align=PP_ALIGN.LEFT)
text(s, cx0 + 8 * CW + 0.1, yx, 1.1, CH, "rs2", 22, True, align=PP_ALIGN.LEFT)
trap = shape(s, MSO_SHAPE.TRAPEZOID, cx0, 3.8, 8 * CW, 0.65, fill=LIGHT)
trap._element.spPr.find(qn("a:xfrm")).set("flipV", "1")
text(s, cx0, 3.8, 8 * CW, 0.65, "Adder Tree", 22, True)
mx = cx0 + 4 * CW                                        # the middle
line(s, mx, 4.45, mx, 4.8, head=True)
plus = shape(s, MSO_SHAPE.OVAL, mx - 0.25, 4.8, 0.5, 0.5, fill=WHITE)
text(s, mx - 0.25, 4.8, 0.5, 0.5, "+", 26, True)
box(s, 5.55, 4.8, 1.9, 0.5, "Total", 22)
line(s, mx - 0.25, 5.05, 7.45, 5.05, head=True)
line(s, 6.5, 5.3, 6.5, 5.7)
line(s, 6.5, 5.7, mx, 5.7)
line(s, mx, 5.7, mx, 5.3, head=True)
line(s, 3.0, 2.3, cx0, 2.3, head=True)
text(s, 3.0, 1.85, 2.0, 0.45, "MAC", 20, True)
line(s, 5.55, 5.05, 3.0, 5.05, head=True)
text(s, 3.0, 4.55, 2.0, 0.45, "READ", 20, True)
text(s, 0.6, 6.25, 12.25, 0.5, "Instructions: CLEAR, [[MAC]], READ   ■   One MAC per cycle   ■   Rocket source unchanged",
     20, True)
notes(s, "dot8 sits on RoCC, so the core is unchanged. MAC takes eight weights in rs1 and eight inputs in rs2, "
         "multiplies the pairs, adds them in a three-level tree and adds that to a 32-bit total, one MAC every "
         "cycle. READ returns the total once per dot product; CLEAR zeroes it. In C each one is a line of inline "
         "assembly; GCC is unchanged.")

# 6  Why inside the core
s = prs.slides.add_slide(L_CONTENT)
title(s, "Why Inside the Core")
bullets(s, ["Adding dot8 is an RTL change",
            ("A new block on the core's existing coprocessor port", 1),
            "Operands come straight from the pipeline",
            ("Two 64-bit registers per instruction, one MAC per cycle", 1),
            "A separate accelerator chip pays link latency on every transfer",
            ("So it must send large batches to hide that latency", 1),
            "Same idea as Apple: CPU, GPU and Neural Engine on one die"],
        box=(0.92, 1.35, 11.5, 5.4), size=24, sub=20, gap=12)
notes(s, "Because dot8 sits inside the core, each instruction hands it two full registers from the pipeline: no "
         "bus, no driver, no copying. An accelerator on another chip has to cross a board-level link, so it only "
         "pays off when it moves a lot of data per transfer. Apple's M-series chips follow the same idea.")

# 7  Simulation
s = prs.slides.add_slide(L_CONTENT)
title(s, "Methodology: Simulation")
for (bx, head, body) in ((0.92, "Before: Rocket", ["rocket-chip DefaultConfig, unchanged", "Runs plain C"]),
                         (6.82, "After: Rocket + [[dot8]]", ["The same configuration + dot8 on RoCC",
                                                             "Runs the dot8 C"])):
    box(s, bx, 1.4, 5.6, 1.75, width=1.5)
    text(s, bx + 0.15, 1.5, 5.3, 0.5, head, 24, True, align=PP_ALIGN.LEFT)
    text(s, bx + 0.15, 2.05, 5.3, 1.0, body, 20, False, align=PP_ALIGN.LEFT, anchor=MSO_ANCHOR.TOP)
bullets(s, ["Cycle-accurate: Rocket's own Verilog, simulated in Verilator",
            "Memory: 0 or +40 cycles added to every request",
            "Fair: one program; plain code takes the same cycles on both cores",
            "Correct: every dot8 result matches the plain C"],
        box=(0.92, 3.5, 11.5, 3.2), size=24, gap=10)
notes(s, "Before is rocket-chip's standard configuration with nothing changed; after is the same with dot8 "
         "attached. The 40-cycle setting stands in for slower memory. Both cores run one program, so the plain "
         "code takes exactly the same number of cycles on both: adding dot8 slowed nothing else down.")

# 8  Benchmarks
s = prs.slides.add_slide(L_PLAIN)
title(s, "Methodology: Benchmarks")
rows = [["Benchmark", "Sizes", "Stands for"],
        ["Dot product", "64, 512, 4,096", "The basic operation"],
        ["Matrix × vector", "64×64, 128×784", "Fully connected layer"],
        ["Matrix × matrix", "16×16×16, 32×32×64", "A layer over a batch"],
        ["3×3 convolution", "8 and 16 channels", "Convolution layer"],
        ["FIR filter", "16 and 64 taps", "Signal processing"],
        ["Digit network", "784 → 128 → 10", "A whole application"]]
table(s, rows, 0.92, 1.4, [3.4, 4.2, 3.9], 0.58, size=22, head_col=False, head_row=True, bold_body=False)
text(s, 0.92, 5.75, 11.5, 0.5, f"8-bit data, 32-bit sums   ■   {compiler} -O2   ■   "
     "12 benchmarks, 2 memory settings", 20, True)
notes(s, "Each kernel runs at a small and a large size; the matrix-vector size 128 by 784 is layer 1 of the digit "
         "network. The network is the full 784-128-10 classifier, one image.")

# 9  One dot product, cycle by cycle
s = prs.slides.add_slide(L_PLAIN)
title(s, "Result: One Dot Product, Cycle by Cycle")
subtitle(s, f"Dot product of {WV['n']} numbers, waveforms from the simulated cores (Verilator)")
picture(s, "slide_waves.png", (W - 11.9) / 2, 1.75, w=11.9)
notes(s, f"These are the waveforms of the two simulated cores on the same dot product. Rocket needs "
         f"{WV['plain_8_macs_cycles']} cycles for its first 8 multiply-accumulates: two loads, a multiply that "
         f"keeps the iterative multiplier busy, an add, two address steps and a branch for each one. With dot8 the "
         f"same core finishes all {WV['n']} in {WV['dot8_64_macs_cycles']} cycles: each dot8 command does 8.")

# 10  Before and after
s = prs.slides.add_slide(L_PLAIN)
title(s, "Result: Before and After")
subtitle(s, "Cycles per multiply-accumulate, every benchmark (lower is better)")
picture(s, "slide_cycles.png", (W - CHART_W) / 2, 1.75, w=CHART_W)
text(s, 0.92, 6.25, 11.5, 0.5, f"Rocket: {min(cpm_b):.0f}–{max(cpm_b):.1f} cycles per MAC    →    "
     f"Rocket + dot8: [[{min(cpm_a):.1f}–{max(cpm_a):.1f}]]", 24, True)
notes(s, "Every bar is cycles divided by multiply-accumulates, so benchmarks of different sizes share one scale. "
      "Rocket spends 11 to 15 cycles on each multiply-accumulate in every benchmark. dot8 brings that to about "
      "one cycle on long dot products and up to three and a half on the shortest loops.")

# 11  Speedup
s = prs.slides.add_slide(L_PLAIN)
title(s, "Result: Speedup")
subtitle(s, f"Every benchmark faster: [[{min(sps):.1f}× to {max(sps):.1f}×]], geometric mean [[{x1(gm)}]]")
picture(s, "slide_speedup.png", (W - CHART_W) / 2, 1.75, w=CHART_W)
text(s, 0.92, 6.25, 11.5, 0.5, "Larger sizes gain more    ■    Slow memory: network "
     f"{x1(sp('net'))} → {x1(sp('net', True))}", 24, True)
notes(s, "Speedup is cycles before divided by cycles after. Within every family the larger size gains more, "
      "because the fixed work around each dot product stays the same. With 40 extra cycles per memory request "
      "the digit network drops to 5.9 times: its 100 KB of weights do not fit in the 16 KB data cache.")

# 12  Speedup breakdown
s = prs.slides.add_slide(L_PLAIN)
title(s, "Result: Where the Speedup Comes From")
subtitle(s, "Dot product of 4,096 numbers: cycles per 8 multiply-accumulates")
BX, BW = 3.8, 8.6
text(s, 0.92, 2.15, 2.8, 0.6, "Rocket", 24, True, align=PP_ALIGN.LEFT)
box(s, BX, 2.15, BW, 0.6, fill=GRAY, line=None)
text(s, BX + BW - 1.4, 2.15, 1.3, 0.6, "%.1f" % plain8, 24, True, WHITE, align=PP_ALIGN.RIGHT)
text(s, 0.92, 3.0, 2.8, 0.6, "Rocket + dot8", 24, True, align=PP_ALIGN.LEFT)
box(s, BX, 3.0, BW * now8 / plain8, 0.6, fill=BLUE, line=None)
text(s, BX + BW * now8 / plain8 + 0.1, 3.0, 1.3, 0.6, "[[%.1f]]" % now8, 24, True, align=PP_ALIGN.LEFT)
eq = [(x1(ir), ["fewer instructions", "%.2f → %.2f per MAC" % (bi("dotL") / 4096, ai("dotL") / 4096)]),
      ("×", None),
      ("%.2f×" % cr, ["fewer cycles per instruction", "%.2f → %.2f" % (bc("dotL") / bi("dotL"),
                                                                     ac("dotL") / ai("dotL"))]),
      ("=", None), ("[[%s]]" % x1(sp("dotL")), ["faster"])]
x = (W - 3 * 3.6 - 2 * 0.6) / 2
for val, lab in eq:
    w = 0.6 if lab is None else 3.6
    text(s, x, 4.2, w, 1.0, val, 54, True)
    if lab:
        text(s, x, 5.2, w, 0.8, lab, 20, False, anchor=MSO_ANCHOR.TOP)
    x += w
notes(s, "The speedup is two factors multiplied. dot8 runs 9.3 times fewer instructions; the proposal predicted "
         "about ten. Each remaining instruction is also cheaper, because the plain loop waits on Rocket's "
         "iterative multiplier. That is how eight MACs per instruction gives more than eight times.")

# 13  Digit recognition
s = prs.slides.add_slide(L_PLAIN)
title(s, "Result: Digit Recognition")
ox = 1.55
picture(s, "slide_digit.png", ox, 1.5, w=2.3, h=2.3)
box(s, ox, 1.5, 2.3, 2.3, width=1.5)
text(s, ox - 0.2, 3.85, 2.7, 0.4, "28 × 28 pixels", 18, False)
line(s, ox + 2.45, 2.65, ox + 3.25, 2.65, head=True)
for (lab, hh, xx) in (("784", 2.3, 3.4), ("128", 1.5, 4.8), ("10", 0.7, 6.2)):
    box(s, ox + xx, 2.65 - hh / 2, 0.95, hh, lab, 22)
line(s, ox + 4.35, 2.65, ox + 4.8, 2.65, head=True)
line(s, ox + 5.75, 2.65, ox + 6.2, 2.65, head=True)
text(s, ox + 3.2, 3.85, 4.2, 0.4, f"8-bit weights, {acc_pct}% accurate", 18, False)
line(s, ox + 7.15, 2.65, ox + 7.95, 2.65, head=True)
text(s, ox + 8.0, 1.75, 1.6, 1.8, f"[[{answer}]]", 96, True)
text(s, ox + 7.3, 3.85, 3.0, 0.4, "Same answer on both", 18, False)
rows = [["", "Rocket", "Rocket + dot8", "Speedup"],
        ["Cycles per image", n(bc("net")), n(ac("net")), x1(sp("net"))],
        ["Memory +40 cycles", n(bc("net", True)), n(ac("net", True)), x1(sp("net", True))]]
table(s, rows, 1.55, 4.55, [3.3, 2.3, 2.6, 2.0], 0.55, size=20, head_row=True, blue_col=3)
notes(s, f"The network from our proposal, trained on MNIST and converted to 8-bit integers: {acc_pct} percent of "
         f"{n(acc_total)} held-out digits right. Layer 1 holds 99 percent of the multiply-accumulates. With slow "
         "memory the gain drops, because layer 1's 100 KB of weights miss in the 16 KB cache.")

# 14  Layout
s = prs.slides.add_slide(L_PLAIN)
title(s, "Result: Layout")
rows = [["Technology", "TSMC 16 nm FinFET"],
        ["Block size", "%.2f × %.2f µm" % (LS["die_w_um"], LS["die_h_um"])],
        ["Transistors", n(LS["transistors"])],
        ["Standard cells", n(LS["logic_cells"])],
        ["Flip-flops", n(LS["flip_flops"])],
        ["Metal layers", str(LS["metal_layers"])],
        ["Supply", "0.8 V"],
        ["Clock target", "1 GHz"],
        ["Setup slack", ("%d ps" % LS["setup_slack_ps"]).replace("-", "−")],
        ["DRC errors", str(LS["drc_violations"])]]
table(s, rows, 0.5, 1.4, [2.6, 3.3], 0.5, size=20)
D = 5.25                                                 # the die picture, inches
DX, DY = W - 0.95 - D, 1.35
picture(s, "layout_die.png", DX, DY, w=D, h=D)
line(s, DX + D + 0.25, DY, DX + D + 0.25, DY + D, head=True, tail=True)
text(s, DX + D + 0.25 - 1.0, DY + D / 2 - 0.2, 2.0, 0.4, "%.2f µm" % LM["die_h_um"], 20, True, rotate=270, fill=WHITE)
line(s, DX, DY + D + 0.28, DX + D, DY + D + 0.28, head=True, tail=True)
text(s, DX + D / 2 - 0.9, DY + D + 0.08, 1.8, 0.4, "%.2f µm" % LM["die_w_um"], 20, True, fill=WHITE)
notes(s, f"The finished block, rendered from the GDS: {LS['die_area_um2']:,.0f} square microns. The gold is the "
         "power rings and stripes on the top two metal layers. Two things are not finished: it misses 1 gigahertz "
         f"by {abs(LS['setup_slack_ps'])} picoseconds, and {LS['drc_violations']} DRC errors remain.")

# 15  Challenges
s = prs.slides.add_slide(L_CONTENT)
title(s, "Challenges")
bullets(s, ["Fair comparison",
            ("Plain code now runs the same, to the cycle, on both cores", 1),
            "Rocket without Chipyard",
            ("Pinned matching Chisel, mill and firtool versions", 1),
            "Unaligned 64-bit loads trap on Rocket",
            ("FIR filter keeps eight shifted copies of its taps", 1),
            "Place and route",
            ("Clock tree, power stripes and pins fixed; DRC errors remain", 1)],
        box=(0.92, 1.35, 11.5, 5.4))
notes(s, "At first the plain code ran up to 2.4 percent apart on the two cores; one program, plain versions first "
         "and a zero start state fixed it. Chisel, mill and firtool only work together at matching versions. "
         "The FIR filter's windows start at any address, so it keeps eight aligned copies of its taps.")

# 16  Conclusion
s = prs.slides.add_slide(L_CONTENT)
title(s, "Conclusion")
bullets(s, [f"[[{x1(sp('net'))}]] faster digit recognition, same answers",
            f"[[{x1(sp('dotL'))}]] faster long dot products, [[{x1(ir)}]] fewer instructions",
            f"[[{LS['die_area_um2']:,.0f} {um2}]] in TSMC 16 nm, Rocket source unchanged",
            "Next limits: the core's own loads, then memory"],
        box=(0.92, 1.45, 11.5, 4.8), gap=20)
notes(s, "A small coprocessor on Rocket's standard port gives a large speedup with identical answers. Most of it "
         "comes from running fewer instructions; the one-cycle MAC adds the rest. Questions?")

assert len(prs.slides) == TOTAL, len(prs.slides)
prs.save(OUT)
print(f"Wrote slides/rocket-dot8.pptx ({TOTAL} slides)")
