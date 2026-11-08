#!/usr/bin/env python3
"""Makes slides/rocket-dot8.pptx, the final presentation, on the ISSCC 2025
slide template, from a results folder and the finished layout.

    python3 slides/build.py            uses results/ (what "make" wrote)
    python3 slides/build.py <folder>   uses another results folder

report/build.sh runs this last, so one command makes the PDF, the .docx and
the .pptx. The deck opens in PowerPoint, Keynote and Google Slides (File >
Import slides).

Every number on the slides comes from the results folder, sw/mnist_net.h and
the layout (report/generated/layout_stats.json and layout_marks.json, which
hw/apr/render_gds.py writes from the GDS, with its two pictures). The charts
are drawn here, in the style of the ISSCC talks: Arial, black axes, blue and
red. They go into report/generated/ as slide_*.png. The diagrams, the
tables and the labels on the layout are PowerPoint shapes, so they can be
edited in the deck.

The look follows the template: its titles (bold Arial), its square bullets
(bold first level, plain second), black text, and pure blue (0000FF) for the
numbers that matter. The template's own slides (the ISSCC instructions) are
dropped, and so is its footer title; the left footer names the course. The
speaker notes are in Comic Sans, 14 pt.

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

for f in ("layout_die.png", "layout_cells.png", "layout_stats.json", "layout_marks.json"):
    if not os.path.exists(os.path.join(GEN, f)):
        sys.exit(f"build.py: report/generated/{f} is missing; run python3 hw/apr/render_gds.py first")

# --- The numbers (the same reading as report/figures.py) -----------------------


def read(name):
    with open(os.path.join(RES, name + ".csv")) as fh:
        return {(r["kernel"], r["shape"]): r for r in csv.DictReader(fh)}


B, A = read("rocket-baseline"), read("rocket")
BD, AD = read("rocket-baseline-latency40"), read("rocket-latency40")
K = {"dotL": ("dot", "n=4096"), "gemvL": ("gemv", "128x784"), "gemmL": ("gemm", "32x32x64"),
     "convL": ("conv3x3", "10x10x16 f16"), "firL": ("fir", "256 out 64 taps"),
     "gemmS": ("gemm", "16x16x16"), "convS": ("conv3x3", "10x10x8 f8"), "firS": ("fir", "256 out 16 taps"),
     "l1": ("mlp", "layer1 784->128"), "net": ("mlp", "784-128-10")}


def bc(k, d=False): return int((BD if d else B)[K[k]]["base_cycles"])
def ac(k, d=False): return int((AD if d else A)[K[k]]["dot8_cycles"])
def bi(k): return int(B[K[k]]["base_instret"])
def ai(k): return int(A[K[k]]["dot8_instret"])
def sp(k, d=False): return bc(k, d) / ac(k, d)
def n(x): return "{:,}".format(x)
def x1(v): return "%.1f×" % v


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

LS = json.load(open(os.path.join(GEN, "layout_stats.json")))
LM = json.load(open(os.path.join(GEN, "layout_marks.json")))
ring_area = LS["die_area_um2"] - LS["logic_area_um2"] - LS["filler_decap_tap_area_um2"]
um2 = "µm²"

# --- Look: the template's Arial and black, plus pure blue and red ---------------
BLACK = RGBColor(0, 0, 0)
WHITE = RGBColor(0xFF, 0xFF, 0xFF)
BLUE = RGBColor(0x00, 0x00, 0xFF)
GRAY = RGBColor(0xA6, 0xA6, 0xA6)
LIGHT = RGBColor(0xD9, 0xD9, 0xD9)
C_BLUE, C_RED = "#0000FF", "#FF0000"                     # the same blue and red in the charts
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

TOTAL = 10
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
    elif "number of slides" in t:                        # right: "of 10 3"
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


def chart_speedup(path, w, h):
    groups = [("dotL", "Dot\nproduct"), ("gemvL", "Matrix ×\nvector"), ("gemmL", "Matrix ×\nmatrix"),
              ("convL", "3×3\nconvolution"), ("firL", "FIR\nfilter"), ("net", "Digit\nnetwork")]
    fig, ax = plt.subplots(figsize=(w, h))
    bw = 0.36
    for j, (d, col, lab) in enumerate(((False, C_BLUE, "Memory: no added delay"),
                                       (True, C_RED, "Memory: +40 cycles per request"))):
        xs = [i + (j - 0.5) * bw for i in range(len(groups))]
        vs = [sp(k, d) for k, _ in groups]
        ax.bar(xs, vs, bw * 0.92, color=col, edgecolor="black", linewidth=1.0, label=lab)
        for x, v in zip(xs, vs):
            ax.text(x, v + 0.25, "%.1f" % v, ha="center", va="bottom", fontsize=15, color=col)
    ax.set_xticks(range(len(groups)))
    ax.set_xticklabels([g for _, g in groups])
    ax.tick_params(axis="x", length=0, pad=8)
    ax.set_ylabel("Speedup (×)")
    ax.set_ylim(0, 15)
    ax.set_xlim(-0.6, len(groups) - 0.4)
    ax.legend(loc="upper right", fontsize=16)
    fig.subplots_adjust(left=0.08, right=0.985, top=0.97, bottom=0.2)
    fig.savefig(path)
    plt.close(fig)


def chart_area(path, w, h):
    parts = [("Logic cells", LS["logic_area_um2"], C_BLUE, "white"),
             ("Fillers, decaps, taps", LS["filler_decap_tap_area_um2"], "#8080FF", "black"),
             ("Power rings", ring_area, "#D9D9F2", "black")]
    fig = plt.figure(figsize=(w, h))
    ax = fig.add_axes([0.0, 0.0, 0.52, 0.88])
    wedges, _ = ax.pie([p[1] for p in parts], colors=[p[2] for p in parts], startangle=90, counterclock=False,
                       wedgeprops=dict(width=0.36, edgecolor="black", linewidth=1.2))
    total = sum(p[1] for p in parts)
    ang = 90.0
    for (lab, v, col, tc), wd in zip(parts, wedges):
        mid = math.radians(ang - 180.0 * v / total)
        ang -= 360.0 * v / total
        ax.text(0.81 * math.cos(mid), 0.81 * math.sin(mid), "%d%%" % round(100 * v / total),
                ha="center", va="center", fontsize=15, color=tc)
    ax.text(0, 0, "{:,.0f} µm²".format(LS["die_area_um2"]), ha="center", va="center", fontsize=19)
    ax.set_aspect("equal")
    fig.text(0.25, 0.95, "Block Area", ha="center", va="center", fontsize=24)
    for i, (lab, v, col, tc) in enumerate(parts):
        y = 0.62 - i * 0.2
        fig.patches.append(plt.Rectangle((0.54, y - 0.055), 0.075, 0.11, transform=fig.transFigure,
                                         facecolor=col, edgecolor="black", linewidth=1.0))
        fig.text(0.64, y, lab, ha="left", va="center", fontsize=17)
    fig.savefig(path)
    plt.close(fig)


def digit_png(path):
    im = Image.new("L", (28, 28))
    im.putdata([255 - 2 * v for v in pixels])            # dark digit on white
    im.resize((560, 560), Image.NEAREST).save(path)


chart_speedup(os.path.join(GEN, "slide_speedup.png"), 11.9, 5.25)
chart_area(os.path.join(GEN, "slide_area.png"), 6.7, 5.0)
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


def table(s, rows, x, y, col_w, row_h, size=20, head_col=True, head_row=False, blue_col=None):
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
            runs(p, str(val), size, True, BLUE if (blue_col == j and i > 0) else BLACK)
            tcPr = cell._tc.get_or_add_tcPr()
            for child in list(tcPr):
                tcPr.remove(child)
            for side in ("a:lnL", "a:lnR", "a:lnT", "a:lnB"):
                ln = etree.SubElement(tcPr, qn(side), w=str(Pt(1.5)), cap="flat", cmpd="sng", algn="ctr")
                sf = etree.SubElement(ln, qn("a:solidFill"))
                etree.SubElement(sf, qn("a:srgbClr"), val="000000")
            gray = (head_col and j == 0) or (head_row and i == 0)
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


# ============================================================================
# 1  Title
s = prs.slides.add_slide(L_TITLE)
runs(s.shapes.title.text_frame.paragraphs[0],
     "Accelerating Neural-Network Inference with a Custom Coprocessor on the RISC-V Rocket Core", 32)
sub = placeholder(s, 1).text_frame
runs(sub.paragraphs[0], "Benjamin Datsko, Angela Li, Jordan Jones, Tzu-Hsuan Lee, Wei-Tung Lai", 20)
sub.add_paragraph()
runs(sub.add_paragraph(), "University of Michigan, Ann Arbor, MI", 20)
drop(s, 10)
notes(s, "We added a small coprocessor, dot8, to the RISC-V Rocket core. One new instruction does eight 8-bit "
         "multiply-accumulates. We measured how much faster that makes common math kernels and a small "
         "digit-recognition network, cycle by cycle on Rocket's own Verilog, and we took the coprocessor "
         "through place and route in TSMC 16 nanometer.")

# 2  Key idea
s = prs.slides.add_slide(L_CONTENT)
title(s, "Key Idea")
SQ, GAP = 0.27, 0.06
text(s, 0.92, 1.25, 11.5, 0.4, "Instructions for 8 multiply-accumulates", 20, False)
gy = 2.2
for (cx, label, count, cols, nsq, col) in ((3.6, "Rocket", "56", 8, 56, GRAY),
                                          (9.7, "Rocket + dot8", "[[6]]", 6, 6, BLUE)):
    gx = cx - (cols * (SQ + GAP) - GAP) / 2
    text(s, cx - 2.0, 1.72, 4.0, 0.42, label, 24, True)
    for k in range(nsq):
        box(s, gx + (k % cols) * (SQ + GAP), gy + (k // cols) * (SQ + GAP), SQ, SQ, fill=col, line=None)
    text(s, cx - 2.0, gy + 7 * (SQ + GAP) + 0.02, 4.0, 0.5, count, 28, True)
bullets(s, ["Inference is mostly 8-bit multiply-accumulates",
            "One 64-bit register holds eight 8-bit numbers"], box=(0.92, 5.35, 11.5, 1.5))
notes(s, "Quantized neural networks store weights and inputs as 8-bit integers, and almost all of the work is "
         "multiply-accumulates: our digit network does about a hundred thousand per image. "
         "Rocket has no packed or vector instructions, so compiled C spends 7 instructions on each one: two loads, "
         "a multiply, an add, two address steps and the loop branch. That's the 56 gray squares for eight of them. "
         "But a 64-bit register already holds eight 8-bit numbers, so one custom instruction that takes two "
         "registers can do all eight. The loop becomes 6 instructions: two 64-bit loads, the dot8 instruction, "
         "two address steps and the branch.")

# 3  Architecture
s = prs.slides.add_slide(L_PLAIN)
title(s, "dot8 Architecture")
box(s, 0.6, 2.0, 2.4, 3.9, "Rocket\nCore", 28, fill=LIGHT)
box(s, 4.9, 1.45, 7.95, 5.25, width=2.25)
text(s, 5.0, 1.5, 1.6, 0.5, "dot8", 28, True, align=PP_ALIGN.LEFT)
CW, CH, cx0 = 0.72, 0.5, 5.55
yw, yx = 2.25, 3.25
for i in range(8):
    x = cx0 + i * CW
    box(s, x, yw, CW, CH, f"w_{{{i}}}", 22, False)
    text(s, x, yw + CH, CW, yx - yw - CH, "×", 22, True)
    box(s, x, yx, CW, CH, f"x_{{{i}}}", 22, False)
    line(s, x + CW / 2, yx + CH, x + CW / 2, 4.2, head=True)
text(s, cx0 + 8 * CW + 0.1, yw, 1.1, CH, "rs1", 22, True, align=PP_ALIGN.LEFT)
text(s, cx0 + 8 * CW + 0.1, yx, 1.1, CH, "rs2", 22, True, align=PP_ALIGN.LEFT)
trap = shape(s, MSO_SHAPE.TRAPEZOID, cx0, 4.2, 8 * CW, 0.7, fill=LIGHT)
trap._element.spPr.find(qn("a:xfrm")).set("flipV", "1")
text(s, cx0, 4.2, 8 * CW, 0.7, "Adder Tree", 22, True)
mx = cx0 + 4 * CW                                        # the middle
line(s, mx, 4.9, mx, 5.3, head=True)
plus = shape(s, MSO_SHAPE.OVAL, mx - 0.25, 5.3, 0.5, 0.5, fill=WHITE)
text(s, mx - 0.25, 5.3, 0.5, 0.5, "+", 26, True)
box(s, 5.55, 5.3, 1.9, 0.5, "Total", 22)
line(s, mx - 0.25, 5.55, 7.45, 5.55, head=True)
line(s, 6.5, 5.8, 6.5, 6.3)
line(s, 6.5, 6.3, mx, 6.3)
line(s, mx, 6.3, mx, 5.8, head=True)
line(s, 3.0, 2.5, cx0, 2.5, head=True)
text(s, 3.0, 2.0, 2.0, 0.45, "MAC", 20, True)
line(s, 5.55, 5.55, 3.0, 5.55, head=True)
text(s, 3.0, 5.05, 2.0, 0.45, "READ", 20, True)
notes(s, "dot8 attaches through RoCC, Rocket's standard coprocessor port, so the core itself is unchanged. "
         "It has three instructions on the RISC-V custom-0 opcode. MAC takes two registers: rs1 holds eight weights "
         "and rs2 eight inputs. Eight multipliers, a three-level adder tree, and the sum goes into a 32-bit running "
         "total, one MAC every cycle. MAC writes no core register, so the core can issue them back to back. "
         "READ returns the total to the core once per dot product, and CLEAR sets it to zero. "
         "In C, each instruction is one line of inline assembly; GCC is unchanged.")

# 4  Kernel speedup
s = prs.slides.add_slide(L_PLAIN)
title(s, "Kernel Speedup")
picture(s, "slide_speedup.png", (W - 11.9) / 2, 1.35, w=11.9)
notes(s, "This is Rocket's own Verilog, simulated cycle by cycle in Verilator: the standard Rocket configuration, "
         "and the same configuration with dot8 attached. The plain C code takes exactly the same number of cycles "
         "on both, so adding dot8 slowed nothing else down. Every dot8 result is checked against the plain C. "
         f"Blue is with the normal memory, red with 40 extra cycles on every memory request. Each kernel is shown at "
         f"its largest size; all fourteen are in the report. Long dot products gain the most, {x1(sp('dotL'))}. "
         f"The digit network gains {x1(sp('net'))}, and {x1(sp('net', True))} with slow memory: its 100 KB of "
         "weights do not fit in the 16 KB data cache, and once the math is nine times faster the misses it used "
         f"to hide set the time. The benchmark is compiled with {compiler}.")

# 5  Digit recognition
s = prs.slides.add_slide(L_PLAIN)
title(s, "Digit Recognition")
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
text(s, ox + 7.8, 3.85, 2.0, 0.4, "Answer", 18, False)
rows = [["", "Rocket", "Rocket + dot8", "Speedup"],
        ["Cycles per image", n(bc("net")), n(ac("net")), x1(sp("net"))],
        ["Memory +40 cycles", n(bc("net", True)), n(ac("net", True)), x1(sp("net", True))]]
table(s, rows, 1.55, 4.55, [3.3, 2.3, 2.6, 2.0], 0.55, size=20, head_row=True, blue_col=3)
notes(s, "This is the network from our proposal, now with real weights: 784 pixels in, 128 hidden values, 10 outputs, "
         f"all in 8-bit integers. We trained it on 8,000 MNIST digits; it gets {acc_pct} percent of {n(acc_total)} "
         f"held-out digits right. The timed image is this {digit}, and both versions answer {answer}. "
         f"One image takes {n(bc('net'))} cycles on Rocket and {n(ac('net'))} with dot8, {x1(sp('net'))} faster. "
         f"With 40 extra cycles on every memory request the gain drops to {x1(sp('net', True))}, because the weights "
         "do not fit in the cache. The C code gives the same answers as the Python training script on all "
         f"{n(acc_total)} test digits.")

# 6  Speedup breakdown
s = prs.slides.add_slide(L_PLAIN)
title(s, "Speedup Breakdown")
text(s, 0.92, 1.35, 11.5, 0.45, "Dot product of 4,096 numbers: cycles per 8 multiply-accumulates", 20, False,
     align=PP_ALIGN.LEFT)
BX, BW = 3.8, 8.6
text(s, 0.92, 2.15, 2.8, 0.6, "Rocket", 24, True, align=PP_ALIGN.LEFT)
box(s, BX, 2.15, BW, 0.6, fill=GRAY, line=None)
text(s, BX + BW - 1.4, 2.15, 1.3, 0.6, "%.1f" % plain8, 24, True, WHITE, align=PP_ALIGN.RIGHT)
text(s, 0.92, 3.0, 2.8, 0.6, "Rocket + dot8", 24, True, align=PP_ALIGN.LEFT)
box(s, BX, 3.0, BW * now8 / plain8, 0.6, fill=BLUE, line=None)
text(s, BX + BW * now8 / plain8 + 0.1, 3.0, 1.3, 0.6, "[[%.1f]]" % now8, 24, True, align=PP_ALIGN.LEFT)
eq = [(x1(ir), "fewer instructions"), ("×", None), ("%.2f×" % cr, "fewer cycles per instruction"),
      ("=", None), ("[[%s]]" % x1(sp("dotL")), "faster")]
x = (W - 3 * 3.6 - 2 * 0.6) / 2
for val, lab in eq:
    w = 0.6 if lab is None else 3.6
    text(s, x, 4.4, w, 1.0, val, 54, True)
    if lab:
        text(s, x, 5.4, w, 0.5, lab, 20, False)
    x += w
notes(s, "Every speedup splits into two factors. On the long dot product, Rocket spends "
         f"{plain8:.0f} cycles on eight multiply-accumulates, and dot8 spends {now8:.1f}. "
         f"First, instructions: {bi('dotL') / 4096:.2f} per multiply-accumulate before, {ai('dotL') / 4096:.2f} after, "
         f"{x1(ir)} fewer; the proposal predicted about ten. "
         f"Second, each remaining instruction is cheaper: the plain loop waits on Rocket's iterative multiplier "
         f"and averages {bc('dotL') / bi('dotL'):.2f} cycles per instruction, the dot8 loop {ac('dotL') / ai('dotL'):.2f}. "
         f"Together that's {x1(sp('dotL'))}. Short dot products gain less, {min(short_sp):.1f} to "
         f"{max(short_sp):.1f} times, because the call, CLEAR, READ and store around each one stay the same. "
         "dot8 itself finishes a MAC every cycle, so the core's loads set the pace from here.")

# 7  Layout
s = prs.slides.add_slide(L_PLAIN)
title(s, "Layout", box=(0.17, 0.4, 6.4, 0.77))
D = 5.75                                                 # the die picture, inches
DX, DY = W - 0.6 - D, 0.45
picture(s, "layout_die.png", DX, DY, w=D, h=D)
sc = D / LM["die_w_um"]


def die_box(r):
    """(x, y, w, h) in inches on the slide for a box in um on the die."""
    return (DX + r["x0"] * sc, DY + (LM["die_h_um"] - r["y0"] - r["h"]) * sc, r["w"] * sc, r["h"] * sc)


for key, lab in (("flops", f"{LS['flip_flops']} Flip-Flops"), ("adders", "Multipliers +\nAdder Tree")):
    x, y, w, h = die_box(LM[key])
    box(s, x, y, w, h, line=WHITE, width=2.25)
    lh = 0.44 * (lab.count("\n") + 1) + 0.08
    ly = y + (h - lh) / 2 if key == "flops" else y + h - lh - 0.25     # clear of the zoom box
    box(s, x + w / 2 - 1.45, ly, 2.9, lh, lab, 20, True, fill=BLACK, line=None, color=WHITE, alpha=0.6)
line(s, DX + D + 0.25, DY, DX + D + 0.25, DY + D, head=True, tail=True)
text(s, DX + D + 0.25 - 1.0, DY + D / 2 - 0.2, 2.0, 0.4, "%.2f µm" % LM["die_h_um"], 20, True, rotate=270, fill=WHITE)
line(s, DX, DY + D + 0.28, DX + D, DY + D + 0.28, head=True, tail=True)
text(s, DX + D / 2 - 0.9, DY + D + 0.08, 1.8, 0.4, "%.2f µm" % LM["die_w_um"], 20, True, fill=WHITE)
# the close-up, with a zoom box on the die
zx, zy, zw, zh = die_box(LM["zoom"])
IW = 5.8
IH = IW * LM["zoom"]["h"] / LM["zoom"]["w"]
IX, IY = 0.5, 2.55
picture(s, "layout_cells.png", IX, IY, w=IW, h=IH)
box(s, IX, IY, IW, IH, width=1.5)
line(s, zx, zy, IX + IW, IY, GRAY, 1.25)                # gray: seen on the die and on white
line(s, zx, zy + zh, IX + IW, IY + IH, GRAY, 1.25)
box(s, zx, zy, zw, max(zh, 0.04), line=WHITE, width=1.5)
zc = LM["zoom_cell"]
fx = IX + (zc["x0"] - LM["zoom"]["x0"]) / LM["zoom"]["w"] * IW
fy = IY + (LM["zoom"]["y0"] + LM["zoom"]["h"] - zc["y0"] - zc["h"]) / LM["zoom"]["h"] * IH
box(s, fx, fy, zc["w"] / LM["zoom"]["w"] * IW, zc["h"] / LM["zoom"]["h"] * IH, line=WHITE, width=2.0, dash=True)
text(s, IX, IY - 0.5, IW, 0.45, "One full adder", 22, True, align=PP_ALIGN.LEFT)
legend = [("Fin", RGBColor(0x7F, 0xE0, 0xB0)), ("Gate", RGBColor(0xE0, 0x45, 0x3A)),
          ("Metal 1", RGBColor(0x3D, 0x7F, 0xFF)), ("Contact", WHITE)]
lx = IX
for lab, col in legend:
    box(s, lx, IY + IH + 0.2, 0.28, 0.28, fill=col, width=1.0)
    text(s, lx + 0.33, IY + IH + 0.12, 1.2, 0.44, lab, 18, False, align=PP_ALIGN.LEFT)
    lx += 1.53
text(s, IX, IY + IH + 0.7, IW, 0.8, "Each gate across the fins is one transistor", 20, False, align=PP_ALIGN.LEFT,
     anchor=MSO_ANCHOR.TOP)
notes(s, "This is our finished layout, rendered from the GDS that Innovus wrote: TSMC 16 nanometer, a square block "
         f"{LM['die_w_um']:.2f} microns on a side. The gold is the top two metal layers: the power rings around the "
         "edge and the power stripes across the block. Underneath, the colours are the eight lower metal layers of "
         "signal wiring; the colours are ours, picked for looks, not a photo. "
         f"Most of the {LS['flip_flops']} flip-flops sit in the top band: the 32-bit total and the 32-bit reply to "
         "the core. Below them is the arithmetic, where most of the full adders and XOR gates are: the eight "
         "multipliers and the adder tree. The boxes mark where the middle 90 percent of each kind of cell is. "
         "On the left is one full adder near the centre, about two microns wide: the green bands are diffusion with "
         "its fins, the red lines are gates, and each gate that crosses fins is one transistor. Above it is the "
         "first metal layer and its contacts.")

# 8  Layout summary
s = prs.slides.add_slide(L_PLAIN)
title(s, "Layout Summary", box=(0.17, 0.4, 6.4, 0.77))
picture(s, "slide_area.png", 0.3, 1.45, w=6.7)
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
table(s, rows, 7.2, 0.45, [2.55, 3.3], 0.56, size=20)
notes(s, f"The numbers come straight from the GDS and the place-and-route reports. The block is "
         f"{LS['die_w_um']:.2f} by {LS['die_h_um']:.2f} microns, {LS['die_area_um2']:,.0f} square microns. "
         f"It holds {n(LS['transistors'])} transistors in {n(LS['logic_cells'])} standard cells, "
         f"{LS['flip_flops']} of them flip-flops. We count a transistor wherever a gate crosses diffusion, "
         "leaving out the dummy gates at the cell edges, and we leave out the fillers, decaps and tap cells. "
         f"The logic cells take {100 * LS['logic_area_um2'] / LS['die_area_um2']:.0f} percent of the block; the power "
         f"rings around it take {100 * ring_area / LS['die_area_um2']:.0f} percent, which is a lot for a block this "
         "small. Ten metal layers. The library corner is typical, 0.8 volts, 25 degrees. "
         f"Two things are not finished: the block misses 1 gigahertz by {abs(LS['setup_slack_ps'])} picoseconds, "
         f"about {1e6 / (1000 - LS['setup_slack_ps']):.0f} megahertz, and Innovus still reports "
         f"{LS['drc_violations']} DRC errors. "
         "The block has no bond pads: it is meant to sit next to the Rocket core inside a larger chip, and that "
         "chip's pad ring would be wire-bonded or bumped. The GDS also has no layer thicknesses, so there is no "
         "height to give.")

# 9  Challenges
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
notes(s, "Four things took the most time. First, a fair comparison: the plain code was up to 2.4 percent apart on the "
         "two cores, from code placement and from random start values. One program for both cores, all plain "
         "versions first, and every register starting at zero fixed it. "
         "Second, building Rocket without Chipyard: Chisel, mill and firtool only work together at matching "
         "versions, so our generator pins all of them, and a small Verilog harness runs the core. "
         "Third, Rocket traps on a 64-bit load from an address that is not a multiple of 8; the FIR filter's windows "
         "start anywhere, so its dot8 version keeps eight shifted, zero-padded copies of the taps. "
         "Fourth, place and route: the clock tree was not being built, a power stripe sat on the core edge, and pins "
         f"sat in the corners. Those are fixed; {LS['drc_violations']} DRC errors are left.")

# 10  Conclusion
s = prs.slides.add_slide(L_CONTENT)
title(s, "Conclusion")
bullets(s, [f"[[{x1(sp('net'))}]] faster digit recognition, same answers",
            f"[[{x1(sp('dotL'))}]] faster long dot products, [[{x1(ir)}]] fewer instructions",
            f"[[{LS['die_area_um2']:,.0f} {um2}]] in TSMC 16 nm, Rocket core unchanged"],
        box=(0.92, 1.45, 11.5, 4.5), gap=20)
notes(s, f"To sum up: a small coprocessor on Rocket's standard port makes the digit network {x1(sp('net'))} faster "
         f"per image and long dot products {x1(sp('dotL'))} faster, with identical answers. Most of it comes from "
         f"running {x1(ir)} fewer instructions; the one-cycle MAC adds the rest. The whole block is "
         f"{LS['die_area_um2']:,.0f} square microns in TSMC 16 nanometer, and the core is unchanged. "
         "The next limits are the core's own loads and then memory. Questions?")

assert len(prs.slides) == TOTAL, len(prs.slides)
prs.save(OUT)
print(f"Wrote slides/rocket-dot8.pptx ({TOTAL} slides)")
