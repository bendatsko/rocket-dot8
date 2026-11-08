#!/usr/bin/env python3
"""Makes report/report.docx from report/report.tex, in the IEEE journal format
of the JSSC paper's Word file (report/JSSC-template.docx), for Word.

    python3 report/to_docx.py          (report/build.sh runs this after the PDF)

The PDF (IEEEtran) and this .docx are the same report: the same text, table,
figures and references, the PDF in the IEEE LaTeX class and the .docx in the
JSSC Word template's own styles, so nothing has to be retyped or reformatted.
What it does:

  1. Renders the TikZ block diagram (Fig. 1) to generated/fig_design.png with
     pdflatex and pdftoppm, and the results figure (generated/fig_results.pdf)
     to generated/fig_results.png, because Word cannot show PDF or TikZ.
  2. Rewrites a copy of report.tex into the LaTeX that pandoc converts
     cleanly: the title, authors, first-page note, abstract and index terms
     become marked paragraphs; figure* and table* (both columns) get marks;
     \\cite{} becomes [n], the bibliography numbered paragraphs, \\ref{} the
     figure and table numbers (tables in Roman numerals, as IEEE), and the few
     math bits (µm², n/8, ≫) plain text.
  3. Runs pandoc (LaTeX to docx) with JSSC-template.docx as the reference: its
     styles, letter page, margins, two columns and header.
  4. Applies the template's formatting: the title and authors across the page,
     the unnumbered first-page note, "Abstract—" and "Index Terms—", headings
     numbered I., II. and A., B., body text in the template's Text style, the
     drop cap, "Fig. 1." and "TABLE I" captions, the figures and the table
     across both columns, the references, and the running head.

JSSC-template.docx is the JSSC paper's Word file with its text, pictures,
notes and names removed: only its styles, page setup and header remain.

Needs: pandoc, pdflatex, pdftoppm (poppler) and the Python package
python-docx. On macOS: brew install pandoc poppler; pip3 install python-docx.
"""
import copy
import os
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
TEX = os.path.join(HERE, "report.tex")
GEN = os.path.join(HERE, "generated")
TEMPLATE = os.path.join(HERE, "JSSC-template.docx")
OUT = os.path.join(HERE, "report.docx")


def die(msg):
    sys.exit("to_docx.py: " + msg)


def need(tool, hint):
    if shutil.which(tool) is None:
        die(f"{tool} is not installed ({hint})")


need("pandoc", "macOS: brew install pandoc; Ubuntu: sudo apt install pandoc")
need("pdflatex", "install TeX Live or MacTeX")
need("pdftoppm", "macOS: brew install poppler; Ubuntu: sudo apt install poppler-utils")
try:
    import docx  # noqa: F401  (python-docx)
    from docx.oxml import OxmlElement
    from docx.oxml.ns import qn
    from docx.shared import Pt, Inches, Emu
    from lxml import etree
except ImportError:
    die("the Python package python-docx is missing (pip3 install python-docx)")
if not os.path.exists(TEMPLATE):
    die("report/JSSC-template.docx is missing")

src = open(TEX, encoding="utf-8").read()
preamble = src[:src.index(r"\begin{document}")]
doc = src[src.index(r"\begin{document}") + len(r"\begin{document}"):src.index(r"\end{document}")]


# --- 1. The pictures ------------------------------------------------------------

def render_design_figure():
    """The tikzpicture of Fig. 1, compiled on its own and rasterized."""
    m = re.search(r"\\begin\{tikzpicture\}.*?\\end\{tikzpicture\}", doc, re.S)
    if not m:
        die("no tikzpicture found in report.tex")
    # the font and tikz packages the figure needs, from the report's preamble
    keep = [l for l in preamble.splitlines()
            if re.match(r"\\(usepackage|usetikzlibrary)", l) and not re.search(r"hyperref|microtype", l)]
    tex = ("\\documentclass[tikz,border=2pt]{standalone}\n" + "\n".join(keep) + "\n"
           "\\begin{document}\n" + m.group(0) + "\n\\end{document}\n")
    with tempfile.TemporaryDirectory() as tmp:
        open(os.path.join(tmp, "fig.tex"), "w", encoding="utf-8").write(tex)
        r = subprocess.run(["pdflatex", "-interaction=nonstopmode", "-halt-on-error", "fig.tex"],
                           cwd=tmp, capture_output=True, text=True)
        if r.returncode != 0 or not os.path.exists(os.path.join(tmp, "fig.pdf")):
            die("pdflatex could not render the design figure:\n" + r.stdout[-3000:])
        subprocess.run(["pdftoppm", "-png", "-r", "300", "-singlefile", "fig.pdf", "fig_design"], cwd=tmp, check=True)
        shutil.copy(os.path.join(tmp, "fig_design.png"), os.path.join(GEN, "fig_design.png"))


def render_results_figure():
    pdf = os.path.join(GEN, "fig_results.pdf")
    if not os.path.exists(pdf):
        die("generated/fig_results.pdf is missing; run report/figures.py first (report/build.sh does)")
    subprocess.run(["pdftoppm", "-png", "-r", "300", "-singlefile", pdf, os.path.join(GEN, "fig_results")], check=True)


render_design_figure()
render_results_figure()


# --- 2. A copy of report.tex that pandoc converts cleanly -----------------------

def mark(name):
    return "QQ%sQQ" % name                               # a word pandoc passes through as text


def one(pattern, text, what):
    m = re.search(pattern, text, re.S)
    if not m:
        die("report.tex has no " + what)
    return m.group(1)


title = " ".join(one(r"\\title\{(.*?)\}\s*\n", doc, r"\title").split())
author_block = one(r"\\author\{(.*?)\}\s*\\maketitle", doc, r"\author")
thanks = re.findall(r"\\thanks\{(.*?)\}", author_block, re.S)
authors = " ".join(re.sub(r"%?\s*\\thanks\{.*?\}", "", author_block, flags=re.S).replace("~", " ").split())
running_head = one(r"\\markboth\{(.*?)\}", preamble, r"\markboth")
abstract = one(r"\\begin\{abstract\}(.*?)\\end\{abstract\}", doc, "abstract").strip()
keywords = one(r"\\begin\{IEEEkeywords\}(.*?)\\end\{IEEEkeywords\}", doc, "IEEEkeywords").strip()
body = doc[doc.index(r"\end{IEEEkeywords}") + len(r"\end{IEEEkeywords}"):]

front = (mark("AUTHORS") + " " + authors + "\\footnote{" + "\n\n".join(t.strip() for t in thanks) + "}\n\n"
         + mark("ABSTRACT") + " " + abstract + "\n\n" + mark("KEYWORDS") + " " + keywords + "\n\n")

# the drop cap
body = re.sub(r"\\IEEEPARstart\{(.)\}\{([^}]*)\}", lambda m: mark("DROP") + m.group(1) + m.group(2), body)

# Fig. 1: the tikzpicture (inside \resizebox{...}{!}{% ... }) -> the PNG
body = re.sub(r"\\resizebox\{[^}]*\}\{!\}\{%?\s*\\begin\{tikzpicture\}.*?\\end\{tikzpicture\}\}",
              r"\\includegraphics{generated/fig_design.png}", body, flags=re.S)
body = body.replace("generated/fig_results.pdf", "generated/fig_results.png")

# figure and table numbers, in order of appearance (tables in Roman numerals)
ROMAN = ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"]
labels = {}
for kind, counter, names in (("figure", "fig", [str(i) for i in range(1, 100)]), ("table", "tab", ROMAN)):
    k = 0
    for m in re.finditer(r"\\begin\{%s\*?\}.*?\\label\{(%s:[^}]*)\}" % (kind, counter), body, re.S):
        labels[m.group(1)] = names[k]
        k += 1
body = re.sub(r"\\ref\{([^}]*)\}", lambda m: labels.get(m.group(1), "?"), body)
body = body.replace("~", " ")

# a table's note (the \parbox under it) goes after the table, as its own paragraph
def move_note(m):
    env = m.group(0)
    note = re.search(r"\\parbox\{[^}]*\}\{\\footnotesize\s*(.*?)\}\s*\\end\{table\*?\}", env, re.S)
    if not note:
        return env
    env = env[:note.start()] + "\\end{table%s}" % ("*" if env.startswith("\\begin{table*}") else "") + env[note.end():]
    env = env.replace("\\par\\vspace{4pt}", "")
    return env + "\n\n" + mark("TABLENOTE") + " " + note.group(1).strip() + "\n\n"


body = re.sub(r"\\begin\{table\*?\}.*?\\end\{table\*?\}", move_note, body, flags=re.S)

# figure* and table* span both columns: mark where each starts and ends
body = re.sub(r"\\begin\{(figure|table)\*\}", lambda m: "\n\n" + mark("WIDE") + "\n\n\\begin{%s}" % m.group(1), body)
body = re.sub(r"\\end\{(figure|table)\*\}", lambda m: "\\end{%s}\n\n" % m.group(1) + mark("ENDWIDE") + "\n\n", body)
# the note sits inside the wide block: move ENDWIDE after it
body = re.sub(r"%s\s*(%s .*?\n\n)" % (mark("ENDWIDE"), mark("TABLENOTE")), r"\1" + mark("ENDWIDE") + "\n\n", body, flags=re.S)
# Word has no floats, so each wide block goes where a float would: after the
# paragraph that first mentions it ("Fig. 1", "Table I"); a block that would
# come right after another goes after the next paragraph that mentions it.
blocks = []


def take(m):
    blocks.append(m.group(0))
    return "\n\n"


body = re.sub(r"%s.*?%s\n\n" % (mark("WIDE"), mark("ENDWIDE")), take, body, flags=re.S)
paras_tex = [x for x in re.split(r"\n\s*\n", body)]
after = {}                                                # paragraph index -> blocks after it
last = -1
for blk in blocks:
    lab = re.search(r"\\label\{((fig|tab):[^}]*)\}", blk)
    mention = ("Fig. " if lab.group(2) == "fig" else "Table ") + labels[lab.group(1)]
    hits = [i for i, x in enumerate(paras_tex)
            if re.search(re.escape(mention) + r"(?![0-9IVX])", x) and not x.lstrip().startswith("\\")]
    later = [i for i in hits if i > last] or [i for i in hits if i >= last] or [max(last, 0)]
    last = later[0]
    after.setdefault(last, []).append(blk)
body = "\n\n".join(x + "".join("\n\n" + b for b in after.get(i, [])) for i, x in enumerate(paras_tex))

# citations -> [n] in bibliography order; bibliography -> numbered paragraphs
bib = re.search(r"\\begin\{thebibliography\}\{\d+\}(.*?)\\end\{thebibliography\}", body, re.S)
items = re.findall(r"\\bibitem\{([^}]*)\}\s*(.*?)(?=\\bibitem|\Z)", bib.group(1), re.S)
order = {key: i + 1 for i, (key, _) in enumerate(items)}
refs = "\n\n".join(mark("REF") + "[%d] %s" % (order[k], " ".join(t.split())) for k, t in items)
body = body[:bib.start()] + "\\section*{References}\n\n" + refs + "\n" + body[bib.end():]
body = re.sub(r"\\cite\{([^}]*)\}", lambda m: "[" + "], [".join(str(order[k.strip()]) for k in m.group(1).split(",")) + "]", body)

# the few math bits -> plain text (no equation objects in Word)
def plain_math(t):
    t = t.replace(r"$\mu$m$^2$", "µm²").replace(r"$\mu$", "µ").replace(r"$^2$", "²")
    t = t.replace(r"$n/8$", "\\emph{n}/8").replace(r"$n$", "\\emph{n}")
    t = t.replace(r"$(\text{sum} + b) \gg 11$", "(sum + \\emph{b}) ≫ 11")
    t = re.sub(r"\\x\b\{\}|\\x\b", "×", t)
    return t.replace(r"\,", "\u00a0")


front, body = plain_math(front), plain_math(body)

# the table: put it in directly, without the booktabs rules pandoc does not know
table = open(os.path.join(GEN, "table_results.tex"), encoding="utf-8").read()
table = "\n".join(l for l in table.splitlines() if not re.match(r"\s*(%|\\cmidrule|\\addlinespace)", l))
body = body.replace("\\input{generated/table_results.tex}", table)

# macros for the numbers: pandoc expands \newcommand itself, so keep \input
pre = "\\documentclass{article}\n\\input{generated/numbers.tex}\n\\begin{document}\n"
tmp_tex = os.path.join(HERE, "report_docx_tmp.tex")
open(tmp_tex, "w", encoding="utf-8").write(pre + front + body + "\n\\end{document}\n")


# --- 3. pandoc ---------------------------------------------------------------------

cmd = ["pandoc", tmp_tex, "-f", "latex", "-t", "docx", "-o", OUT, "--resource-path", HERE,
       "--reference-doc", TEMPLATE]
r = subprocess.run(cmd, cwd=HERE, capture_output=True, text=True)
os.remove(tmp_tex)
if r.returncode != 0:
    die("pandoc failed:\n" + r.stderr)
for line in r.stderr.splitlines():
    if "WARNING" in line:
        print("to_docx.py: pandoc:", line)


# --- 4. The JSSC template's formatting ------------------------------------------
# Word rejects a file whose elements are out of the schema's order, so every
# property goes in through put(), which keeps that order.

d = docx.Document(OUT)
body_el = d.element.body
final_sect = body_el.find(qn("w:sectPr"))
TEXT_W = Emu(d.sections[-1].page_width - d.sections[-1].left_margin - d.sections[-1].right_margin)
XML_SPACE = "{http://www.w3.org/XML/1998/namespace}space"

ORDER = {
    "pPr": "pStyle keepNext keepLines pageBreakBefore framePr widowControl numPr suppressLineNumbers pBdr "
           "shd tabs suppressAutoHyphens kinsoku wordWrap overflowPunct topLinePunct autoSpaceDE "
           "autoSpaceDN bidi adjustRightInd snapToGrid spacing ind contextualSpacing mirrorIndents "
           "suppressOverlap jc textDirection textAlignment textboxTightWrap outlineLvl divId cnfStyle "
           "rPr sectPr pPrChange",
    "rPr": "rStyle rFonts b bCs i iCs caps smallCaps strike dstrike outline shadow emboss imprint noProof "
           "snapToGrid vanish webHidden color spacing w kern position sz szCs highlight u effect bdr shd "
           "fitText vertAlign rtl cs em lang eastAsianLayout specVanish oMath",
    "tblPr": "tblStyle tblpPr tblOverlap bidiVisual tblStyleRowBandSize tblStyleColBandSize tblW jc "
             "tblCellSpacing tblInd tblBorders shd tblLayout tblCellMar tblLook tblCaption tblDescription",
    "tcPr": "cnfStyle tcW gridSpan hMerge vMerge tcBorders shd noWrap tcMar textDirection tcFitText vAlign hideMark",
}
ORDER = {k: v.split() for k, v in ORDER.items()}


def el(tag, **attrs):
    e = OxmlElement(tag)
    for k, v in attrs.items():
        e.set(qn("w:" + k), str(v))
    return e


def put(parent, child):
    """Puts child into parent in the schema's order, replacing one of its kind."""
    kind = etree.QName(parent).localname
    name = etree.QName(child).localname
    order = ORDER[kind]
    old = parent.find(child.tag)
    if old is not None:
        parent.remove(old)
    for i, c in enumerate(parent):
        n = etree.QName(c).localname
        if n in order and order.index(n) > order.index(name):
            parent.insert(i, child)
            return child
    parent.append(child)
    return child


def ppr(p):
    return p._p.get_or_add_pPr()


def rpr_of(r):
    x = r.find(qn("w:rPr"))
    if x is None:
        x = el("w:rPr")
        r.insert(0, x)
    return x


def set_style(p, style_id):
    put(ppr(p), el("w:pStyle", val=style_id))


def style_of(p):
    st = p._p.pPr.find(qn("w:pStyle")) if p._p.pPr is not None else None
    return st.get(qn("w:val")) if st is not None else ""


def text_of(p):
    return "".join(t.text or "" for t in p._p.iter(qn("w:t")))


def drop_text(p, prefix):
    """Removes `prefix` from the start of the paragraph's text, run by run."""
    left = prefix
    for t in p._p.iter(qn("w:t")):
        if not left:
            break
        s = t.text or ""
        n = min(len(s), len(left))
        if s[:n] != left[:n]:
            die("unexpected text %r" % s)
        t.text, left = s[n:], left[n:]
        t.set(XML_SPACE, "preserve")


def add_run(p, text, first=True, bold=False, italic=False, size=None, small_caps=False):
    """A new run at the start (first=True) or end of the paragraph."""
    r = el("w:r")
    rpr = el("w:rPr")
    if bold:
        put(rpr, el("w:b"))
    if italic:
        put(rpr, el("w:i"))
    if small_caps:
        put(rpr, el("w:smallCaps"))
    if size:
        put(rpr, el("w:sz", val=int(size * 2)))
        put(rpr, el("w:szCs", val=int(size * 2)))
    if len(rpr):
        r.append(rpr)
    t = el("w:t")
    t.text = text
    t.set(XML_SPACE, "preserve")
    r.append(t)
    if first:
        pp = p._p.pPr
        if pp is not None:
            pp.addnext(r)
        else:
            p._p.insert(0, r)
    else:
        p._p.append(r)
    return r


def runs_size(p, size):
    for r in p._p.iter(qn("w:r")):
        put(rpr_of(r), el("w:sz", val=int(size * 2)))
        put(rpr_of(r), el("w:szCs", val=int(size * 2)))


def section_break(p, cols, first=False):
    """Ends a section at paragraph p: one column or the template's two."""
    s = copy.deepcopy(final_sect)
    for a in list(s.attrib):
        del s.attrib[a]
    c = s.find(qn("w:cols"))
    if cols == 1:
        for a in list(c.attrib):
            del c.attrib[a]
        c.set(qn("w:space"), "288")
    t = s.find(qn("w:type"))
    if t is None:
        t = el("w:type")
        s.insert(1, t)
    t.set(qn("w:val"), "continuous")
    if not first:                                        # pages are numbered from 1 once
        n = s.find(qn("w:pgNumType"))
        if n is not None:
            s.remove(n)
    put(ppr(p), s)


def carrier(p):
    """An empty, 1-point paragraph that only holds a section break. (No exact
    line height: LibreOffice gives it to the next paragraph, and a picture
    there would be cut to one point.)"""
    for r in list(p._p.findall(qn("w:r"))):
        p._p.remove(r)
    pp = ppr(p)
    for child in list(pp):
        pp.remove(child)
    put(pp, el("w:spacing", before=0, after=0))
    rpr = el("w:rPr")
    put(rpr, el("w:sz", val=2))
    put(pp, rpr)


by_mark = {}
for p in d.paragraphs:
    m = re.match(r"QQ([A-Z]+)QQ", text_of(p))
    if m:
        by_mark.setdefault(m.group(1), []).append(p)

# Title and authors: across the page, then the two columns start
auth = by_mark["AUTHORS"][0]
drop_text(auth, mark("AUTHORS") + " ")
for child in list(ppr(auth)):
    ppr(auth).remove(child)
put(ppr(auth), el("w:spacing", after=320))
put(ppr(auth), el("w:jc", val="center"))
runs_size(auth, 11)
tp = auth.insert_paragraph_before()
put(ppr(tp), el("w:spacing", after=200))
put(ppr(tp), el("w:jc", val="center"))
add_run(tp, title, size=24)
section_break(auth, 1, first=True)
n = final_sect.find(qn("w:pgNumType"))
if n is not None:
    final_sect.remove(n)
# the first-page note has no mark, like the template's (its mark is a space)
fpart = [rel.target_part for rel in d.part.rels.values() if rel.reltype.endswith("/footnotes")][0]
fx = fpart._element if hasattr(fpart, "_element") else etree.fromstring(fpart.blob)
for ref in auth._p.iter(qn("w:footnoteReference")):
    ref.set(qn("w:customMarkFollows"), "1")
    sp = el("w:t")
    sp.text = " "
    sp.set(XML_SPACE, "preserve")
    ref.addnext(sp)
    for fn in fx.findall(qn("w:footnote")):
        if fn.get(qn("w:id")) != ref.get(qn("w:id")):
            continue
        for fr in list(fn.iter(qn("w:footnoteRef"))):
            run = fr.getparent()
            run.remove(fr)
            t = el("w:t")
            t.text = " "
            t.set(XML_SPACE, "preserve")
            run.append(t)
        for fp in fn.findall(qn("w:p")):
            pp = fp.find(qn("w:pPr"))
            if pp is None:
                pp = el("w:pPr")
                fp.insert(0, pp)
            put(pp, el("w:pStyle", val="FootnoteText"))
if not hasattr(fpart, "_element"):
    fpart._blob = etree.tostring(fx, xml_declaration=True, encoding="UTF-8", standalone=True)

# Abstract and index terms
ab = by_mark["ABSTRACT"][0]
drop_text(ab, mark("ABSTRACT") + " ")
set_style(ab, "Abstract")
add_run(ab, "—", bold=True)
add_run(ab, "Abstract", bold=True, italic=True)
kw = by_mark["KEYWORDS"][0]
drop_text(kw, mark("KEYWORDS") + " ")
set_style(kw, "IndexTerms")
put(ppr(kw), el("w:spacing", after=120))
add_run(kw, "—", bold=True)
add_run(kw, "Index Terms", bold=True, italic=True)

# Headings: I., II., ... and A., B., ...; References has no number
sec, sub = 0, 0
for p in d.paragraphs:
    s = style_of(p)
    if s == "Heading1":
        if text_of(p).strip() == "References":
            continue
        sec += 1
        sub = 0
        add_run(p, ROMAN[sec - 1] + ". ")
    elif s == "Heading2":
        sub += 1
        num = el("w:numPr")
        num.append(el("w:ilvl", val=0))
        num.append(el("w:numId", val=0))                # the letter is text, as in the template
        put(ppr(p), num)
        add_run(p, "ABCDEFGHIJ"[sub - 1] + ". ")

# Body text in the template's Text style
for p in d.paragraphs:
    if style_of(p) in ("BodyText", "FirstParagraph", "Compact"):
        set_style(p, "Text")

# The drop cap: the first letter three lines tall, the rest of the word in capitals
for p in by_mark.get("DROP", []):
    drop_text(p, mark("DROP"))
    t0 = next(t for t in p._p.iter(qn("w:t")) if t.text)
    letter, rest = t0.text[0], t0.text[1:]
    word = rest.split(" ", 1)
    t0.text = word[0].upper() + (" " + word[1] if len(word) > 1 else "")
    t0.set(XML_SPACE, "preserve")
    put(ppr(p), el("w:ind", firstLine=0))
    dc = p.insert_paragraph_before()
    put(ppr(dc), el("w:keepNext"))
    put(ppr(dc), el("w:framePr", dropCap="drop", lines=3, wrap="around", vAnchor="text", hAnchor="text"))
    put(ppr(dc), el("w:spacing", line=724, lineRule="exact"))
    put(ppr(dc), el("w:jc", val="both"))
    put(ppr(dc), el("w:textAlignment", val="baseline"))
    r = add_run(dc, letter, size=48.5, small_caps=True)
    put(rpr_of(r), el("w:position", val=-9))

# Figures: centered pictures, "Fig. n." captions in the template's Figure Caption style
fig_n = 0
for p in d.paragraphs:
    s = style_of(p)
    if p._p.find(".//" + qn("w:drawing")) is not None:
        set_style(p, "Normal")
        put(ppr(p), el("w:keepNext"))
        put(ppr(p), el("w:spacing", before=120, after=60))
        put(ppr(p), el("w:jc", val="center"))
    elif s == "ImageCaption":
        fig_n += 1
        set_style(p, "FigureCaption")
        put(ppr(p), el("w:spacing", after=200))
        add_run(p, " ")
        add_run(p, "Fig. %d." % fig_n, bold=True)
# picture sizes: the block diagram at 86% of the page's text width (as the PDF), the results at 100%
WP = "{http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing}"
for inline, frac in zip(body_el.iter(WP + "inline"), (0.86, 1.0)):
    ext = inline.find(WP + "extent")
    cx, cy = int(ext.get("cx")), int(ext.get("cy"))
    w = int(TEXT_W * frac)
    h = int(cy * w / cx)
    ext.set("cx", str(w))
    ext.set("cy", str(h))
    for x in inline.iter("{http://schemas.openxmlformats.org/drawingml/2006/main}ext"):
        if x.get("cx") is not None:
            x.set("cx", str(w))
            x.set("cy", str(h))

# Tables: "TABLE I" and its title above, in the template's Table Title style
tab_n = 0
for p in d.paragraphs:
    if style_of(p) == "TableCaption":
        tab_n += 1
        set_style(p, "TableTitle")
        put(ppr(p), el("w:keepNext"))
        put(ppr(p), el("w:spacing", after=80))
        head = p.insert_paragraph_before()
        set_style(head, "TableTitle")
        put(ppr(head), el("w:keepNext"))
        put(ppr(head), el("w:spacing", before=120))
        add_run(head, "TABLE " + ROMAN[tab_n - 1])
for p in by_mark.get("TABLENOTE", []):
    drop_text(p, mark("TABLENOTE") + " ")
    set_style(p, "FigureCaption")
    put(ppr(p), el("w:spacing", before=60, after=200))

for t in d.tables:
    # merge the group headings pandoc repeats into one cell each
    top = t.rows[0].cells
    i = 0
    while i < len(top):
        j = i
        while j + 1 < len(top) and top[j + 1].text == top[i].text and top[i].text.strip():
            j += 1
        if j > i:
            merged = top[i].merge(top[j])
            text = top[i].text
            for q in merged.paragraphs[1:]:
                q._element.getparent().remove(q._element)
            merged.paragraphs[0].runs[0].text = text
            for r_ in merged.paragraphs[0].runs[1:]:
                r_.text = ""
        i = j + 1
    tblPr = t._tbl.tblPr
    for tag in ("tblStyle", "tblLook"):
        old = tblPr.find(qn("w:" + tag))
        if old is not None:
            tblPr.remove(old)
    # column widths that fit the numbers (the page's 7.2 in of text), fixed
    widths = [0.7, 1.05, 0.7, 0.85, 0.75, 0.7, 0.6, 0.85, 0.95]
    if len(t.columns) == len(widths):
        t.autofit = False
        for row in t.rows:
            for cell, w in zip(row.cells, widths):
                cell.width = Inches(w)
        for gc, w in zip(t._tbl.tblGrid.findall(qn("w:gridCol")), widths):
            gc.set(qn("w:w"), str(int(w * 1440)))
        put(tblPr, el("w:tblW", type="dxa", w=int(sum(widths) * 1440)))
        put(tblPr, el("w:tblLayout", type="fixed"))
    put(tblPr, el("w:jc", val="center"))
    borders = el("w:tblBorders")
    for side in ("top", "bottom"):                       # the rules of the PDF's table
        borders.append(el("w:" + side, val="single", sz=8, space=0, color="000000"))
    put(tblPr, borders)
    # a thin rule under the column headings
    for cell in t.rows[1].cells:
        b = el("w:tcBorders")
        b.append(el("w:bottom", val="single", sz=4, space=0, color="000000"))
        put(cell._tc.get_or_add_tcPr(), b)
    for k, row in enumerate(t.rows):
        for j, cell in enumerate(row.cells):
            for q in cell.paragraphs:
                set_style(q, "Normal")
                if k < len(t.rows) - 1:
                    put(ppr(q), el("w:keepNext"))
                put(ppr(q), el("w:spacing", before=0, after=0))
                put(ppr(q), el("w:jc", val="left" if j < 2 else ("center" if k == 0 else "right")))
                runs_size(q, 8)

# References: the template's Bibliography style, "[n]" then a tab
for p in by_mark.get("REF", []):
    drop_text(p, mark("REF"))
    set_style(p, "Bibliography")
    t0 = next(t for t in p._p.iter(qn("w:t")) if t.text)
    m = re.match(r"(\[\d+\]) ", t0.text)
    t0.text = t0.text[m.end():]
    r = add_run(p, m.group(1))
    tab = el("w:r")
    tab.append(el("w:tab"))
    r.addnext(tab)
    runs_size(p, 8)

# Figures and the table across both columns: a section break before and after
for p in by_mark.get("WIDE", []):
    carrier(p)
    section_break(p, 2)
for p in by_mark.get("ENDWIDE", []):
    carrier(p)
    section_break(p, 1)

# Code (pandoc's Verbatim Char, which the template does not have) in Courier New
for r in body_el.iter(qn("w:r")):
    rp = r.find(qn("w:rPr"))
    st = rp.find(qn("w:rStyle")) if rp is not None else None
    if st is not None and st.get(qn("w:val")) == "VerbatimChar":
        rp.remove(st)
        put(rp, el("w:rFonts", ascii="Courier New", hAnsi="Courier New", cs="Courier New"))
        put(rp, el("w:sz", val=18))
        put(rp, el("w:szCs", val=18))

# The running head (the template's "manuscript ID" line) and the document's properties
for sect in d.sections:
    for hp in sect.header.paragraphs:
        if "REPLACE THIS LINE" in hp.text:
            for i, run in enumerate(hp.runs):
                run.text = running_head if i == 0 else ""
d.core_properties.title = title
d.core_properties.author = authors
d.core_properties.comments = ""
d.save(OUT)

# Two of pandoc's own slips that a strict reader rejects: 4-digit list ids
# (they must be 8) and its settings out of the schema's order.
import zipfile                                           # noqa: E402
SETTINGS_ORDER = """writeProtection view zoom removePersonalInformation removeDateAndTime
 doNotDisplayPageBoundaries displayBackgroundShape printPostScriptOverText printFractionalCharacterWidth
 printFormsData embedTrueTypeFonts embedSystemFonts saveSubsetFonts saveFormsData mirrorMargins
 alignBordersAndEdges bordersDoNotSurroundHeader bordersDoNotSurroundFooter gutterAtTop
 hideSpellingErrors hideGrammaticalErrors activeWritingStyle proofState formsDesign attachedTemplate
 linkStyles stylePaneFormatFilter stylePaneSortMethod documentType mailMerge revisionView
 trackRevisions doNotTrackMoves doNotTrackFormatting documentProtection autoFormatOverride
 styleLockTheme styleLockQFSet defaultTabStop autoHyphenation consecutiveHyphenLimit hyphenationZone
 doNotHyphenateCaps showEnvelope summaryLength clickAndTypeStyle defaultTableStyle evenAndOddHeaders
 bookFoldRevPrinting bookFoldPrinting bookFoldPrintingSheets drawingGridHorizontalSpacing
 drawingGridVerticalSpacing displayHorizontalDrawingGridEvery displayVerticalDrawingGridEvery
 doNotUseMarginsForDrawingGridOrigin drawingGridHorizontalOrigin drawingGridVerticalOrigin
 doNotShadeFormData noPunctuationKerning characterSpacingControl printTwoOnOne
 strictFirstAndLastChars noLineBreaksAfter noLineBreaksBefore savePreviewPicture
 doNotValidateAgainstSchema saveInvalidXml ignoreMixedContent alwaysShowPlaceholderText
 doNotDemarcateInvalidXml saveXmlDataOnly useXSLTWhenSaving saveThroughXslt showXMLTags
 alwaysMergeEmptyNamespace updateFields hdrShapeDefaults footnotePr endnotePr compat docVars rsids
 mathPr attachedSchema themeFontLang clrSchemeMapping doNotIncludeSubdocsInStats
 doNotAutoCompressPictures forceUpgrade captions readModeInkLockDown smartTagType schemaLibrary
 shapeDefaults doNotEmbedSmartTags decimalSymbol listSeparator""".split()
with zipfile.ZipFile(OUT) as z:
    parts = {i: z.read(i.filename) for i in z.infolist()}
for info in list(parts):
    if info.filename == "word/numbering.xml":
        parts[info] = re.sub(rb'(<w:nsid w:val=")([0-9A-Fa-f]{1,7})(")',
                             lambda m: m.group(1) + m.group(2).rjust(8, b"0") + m.group(3), parts[info])
    elif info.filename == "word/settings.xml":
        x = etree.fromstring(parts[info])
        kids = list(x)
        for c in kids:
            x.remove(c)
        rank = {n: i for i, n in enumerate(SETTINGS_ORDER)}
        for c in sorted(kids, key=lambda c: rank.get(etree.QName(c).localname, len(rank))):
            x.append(c)
        parts[info] = etree.tostring(x, xml_declaration=True, encoding="UTF-8", standalone=True)
with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED) as z:
    for info, data in parts.items():
        z.writestr(info, data)
print("Wrote report/report.docx")
