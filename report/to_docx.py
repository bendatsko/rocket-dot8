#!/usr/bin/env python3
"""Makes report/report.docx from report/report.tex, for Google Docs or Word.

    python3 report/to_docx.py          (report/build.sh runs this after the PDF)

The PDF stays the real report; this is the same text, table, figures and
references in a .docx, with the same fonts and margins, so nothing has to be
retyped or reformatted. What it does:

  1. Renders the TikZ block diagram (Figure 1) to generated/fig_design.png
     with pdflatex and pdftoppm, and the results figure (generated/
     fig_results.pdf) to generated/fig_results.png, because Word cannot show
     PDF or TikZ pictures.
  2. Rewrites a copy of report.tex into the subset of LaTeX that pandoc
     converts cleanly: the title block becomes document metadata, the
     pictures become \\includegraphics of the PNGs, \\cite{} becomes [n],
     the bibliography becomes numbered paragraphs, Table/Figure references
     become their numbers, and the few math bits (µm², n/8, ≫) become plain
     text so Google Docs does not get equation objects.
  3. Runs pandoc (LaTeX to docx).
  4. Sets the fonts, sizes and margins in the .docx to the PDF's: Times
     11 pt body, bold headings, Helvetica/Arial captions, 0.8 in margins.

Needs: pandoc, pdflatex, pdftoppm (poppler) and the Python package
python-docx. On macOS: brew install pandoc poppler; pip3 install python-docx.
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
TEX = os.path.join(HERE, "report.tex")
GEN = os.path.join(HERE, "generated")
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
    from docx.shared import Pt, Inches, RGBColor
    from docx.enum.text import WD_ALIGN_PARAGRAPH
except ImportError:
    die("the Python package python-docx is missing (pip3 install python-docx)")

src = open(TEX, encoding="utf-8").read()


# --- 1. The pictures ------------------------------------------------------------

def render_design_figure():
    """The tikzpicture of Figure 1, compiled on its own and rasterized."""
    m = re.search(r"\\begin\{tikzpicture\}.*?\\end\{tikzpicture\}", src, re.S)
    if not m:
        die("no tikzpicture found in report.tex")
    preamble = src[:src.index(r"\begin{document}")]
    # the font and tikz packages the figure needs, from the report's preamble
    keep = [l for l in preamble.splitlines()
            if re.match(r"\\(usepackage|usetikzlibrary)", l) and not re.search(r"geometry|titlesec|hyperref|caption|microtype", l)]
    doc = ("\\documentclass[tikz,border=2pt]{standalone}\n" + "\n".join(keep) + "\n"
           "\\begin{document}\n" + m.group(0) + "\n\\end{document}\n")
    with tempfile.TemporaryDirectory() as tmp:
        open(os.path.join(tmp, "fig.tex"), "w", encoding="utf-8").write(doc)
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

body = src[src.index(r"\begin{document}") + len(r"\begin{document}"):src.index(r"\end{document}")]

# the title block -> metadata (set below), nothing in the body
tb = re.search(r"\\begin\{center\}.*?\\end\{center\}", body, re.S)
title_block = tb.group(0)
body = body.replace(title_block, "")
title = " ".join(re.search(r"\{\\LARGE\\bfseries (.*?)\\par\}", title_block, re.S).group(1)
                 .replace("\\\\[2pt]", " ").split())
authors = re.search(r"\{\\normalsize (.*?)\\par\}", title_block, re.S).group(1)
authors = [a.strip() for a in authors.split("\\quad")]
sub = re.search(r"\{\\small\\color\{black!70\} (.*?)\\par\}", title_block, re.S).group(1)
sub = re.sub(r"\\,\\textperiodcentered\\,", " · ", sub).strip()

# Figure 1: the tikzpicture (inside \resizebox{...}{!}{% ... }) -> the PNG
body = re.sub(r"\\resizebox\{[^}]*\}\{!\}\{%?\s*\\begin\{tikzpicture\}.*?\\end\{tikzpicture\}\}",
              r"\\includegraphics[width=0.86\\linewidth]{generated/fig_design.png}", body, flags=re.S)
body = body.replace("generated/fig_results.pdf", "generated/fig_results.png")

# figure and table numbers, in order of appearance
labels = {}
for kind, counter in (("figure", "fig"), ("table", "tab")):
    k = 0
    for m in re.finditer(r"\\begin\{%s\}.*?\\label\{(%s:[^}]*)\}" % (kind, counter), body, re.S):
        k += 1
        labels[m.group(1)] = k
body = re.sub(r"\\ref\{([^}]*)\}", lambda m: str(labels.get(m.group(1), "?")), body)
# "Figure~2b" -> "Figure 2b"
body = body.replace("~", " ")

# captions get their own numbers (the PDF's LaTeX adds them; pandoc's docx does not)
def number_captions(kind, word, text):
    k = [0]

    def repl(m):
        k[0] += 1
        return "\\caption{\\textbf{%s %d.} " % (word, k[0])
    return re.sub(r"\\begin\{%s\}" % kind + r"(.*?)\\caption\{", lambda m: "\\begin{%s}" % kind + m.group(1) + repl(m), text, flags=re.S)


body = number_captions("figure", "Figure", body)
body = number_captions("table", "Table", body)

# citations -> [n] in bibliography order; bibliography -> numbered paragraphs
bib = re.search(r"\\begin\{thebibliography\}\{9\}(.*?)\\end\{thebibliography\}", body, re.S)
items = re.findall(r"\\bibitem\{([^}]*)\}\s*(.*?)(?=\\bibitem|\Z)", bib.group(1).replace("\\setlength{\\itemsep}{0pt}\\setlength{\\parskip}{0pt}", ""), re.S)
order = {key: i + 1 for i, (key, _) in enumerate(items)}
refs = "\n\n".join("[%d] %s" % (order[k], " ".join(t.split())) for k, t in items)
body = body[:bib.start()] + "\\section{References}\n\n" + refs + "\n" + body[bib.end():]
body = re.sub(r"\\cite\{([^}]*)\}", lambda m: "[" + ", ".join(str(order[k.strip()]) for k in m.group(1).split(",")) + "]", body)
body = re.sub(r"\\renewcommand\{\\refname\}\{References\}|\\begingroup|\\endgroup|\\footnotesize", "", body)

# the few math bits -> plain text (no equation objects in Word / Google Docs)
body = body.replace(r"$\mu$m$^2$", "µm²").replace(r"$\mu$", "µ").replace(r"$^2$", "²")
body = body.replace(r"$n/8$", "\\emph{n}/8").replace(r"$n$", "\\emph{n}")
body = body.replace(r"$(\text{sum} + b) \gg 11$", "(sum + \\emph{b}) ≫ 11")
body = re.sub(r"\\x\b\{\}|\\x\b", "×", body)
body = body.replace(r"\,", " ")

# the table: put it in directly, without the booktabs rules pandoc does not know
table = open(os.path.join(GEN, "table_results.tex"), encoding="utf-8").read()
table = "\n".join(l for l in table.splitlines()
                  if not re.match(r"\s*(%|\\cmidrule|\\addlinespace)", l))
body = body.replace("\\input{generated/table_results.tex}", table)

# macros for the numbers: pandoc expands \newcommand itself, so keep \input
pre = "\\documentclass{article}\n\\input{generated/numbers.tex}\n\\begin{document}\n"
tmp_tex = os.path.join(HERE, "report_docx_tmp.tex")
open(tmp_tex, "w", encoding="utf-8").write(pre + body + "\n\\end{document}\n")


# --- 3. pandoc ---------------------------------------------------------------------

cmd = ["pandoc", tmp_tex, "-f", "latex", "-t", "docx", "-o", OUT, "--resource-path", HERE,
       "-M", "title=" + title, "-M", "date=" + sub]
for a in authors:
    cmd += ["-M", "author=" + a]
r = subprocess.run(cmd, cwd=HERE, capture_output=True, text=True)
os.remove(tmp_tex)
if r.returncode != 0:
    die("pandoc failed:\n" + r.stderr)
for line in r.stderr.splitlines():
    if "WARNING" in line:
        print("to_docx.py: pandoc:", line)


# --- 4. Fonts, sizes, margins: the PDF's -----------------------------------------

d = docx.Document(OUT)
for s in d.sections:
    s.left_margin = s.right_margin = s.top_margin = s.bottom_margin = Inches(0.8)


def font(style, name, size, bold=None, color=None, italic=None):
    f = style.font
    f.name = name
    f.size = Pt(size)
    if bold is not None:
        f.bold = bold
    if italic is not None:
        f.italic = italic
    if color is not None:
        f.color.rgb = RGBColor(*color)
    # east-asian font slot too, or Word may pick another font
    rpr = style.element.get_or_add_rPr()
    rfonts = rpr.find("{http://schemas.openxmlformats.org/wordprocessingml/2006/main}rFonts")
    if rfonts is None:
        rfonts = rpr.makeelement("{http://schemas.openxmlformats.org/wordprocessingml/2006/main}rFonts", {})
        rpr.insert(0, rfonts)
    for k in ("ascii", "hAnsi", "eastAsia", "cs"):
        rfonts.set("{http://schemas.openxmlformats.org/wordprocessingml/2006/main}" + k, name)
    # pandoc's styles name a theme font too, which would win over the name set here
    for k in ("asciiTheme", "hAnsiTheme", "eastAsiaTheme", "cstheme"):
        rfonts.attrib.pop("{http://schemas.openxmlformats.org/wordprocessingml/2006/main}" + k, None)


class Styles:
    """d.styles by name, whatever the case pandoc wrote ("Heading 1" / "heading 1")."""

    def __init__(self, styles):
        self.by = {x.name.lower(): x for x in styles if x.name}

    def __getitem__(self, name):
        return self.by[name.lower()]

    def __contains__(self, name):
        return name.lower() in self.by


st = Styles(d.styles)
font(st["Normal"], "Times New Roman", 11)
st["Normal"].paragraph_format.space_after = Pt(4)
st["Normal"].paragraph_format.space_before = Pt(0)
for name in ("Body Text", "First Paragraph", "Compact"):
    if name in st:
        font(st[name], "Times New Roman", 11)
        st[name].paragraph_format.space_after = Pt(4)
        st[name].paragraph_format.first_line_indent = Inches(0)
font(st["Title"], "Times New Roman", 17, bold=True, color=(0, 0, 0))
st["Title"].paragraph_format.alignment = WD_ALIGN_PARAGRAPH.CENTER
st["Title"].paragraph_format.space_after = Pt(6)
for name in ("Author", "Date"):
    if name in st:
        font(st[name], "Times New Roman", 11 if name == "Author" else 9, bold=False, color=(0x4D, 0x4D, 0x4D) if name == "Date" else (0, 0, 0))
        st[name].paragraph_format.alignment = WD_ALIGN_PARAGRAPH.CENTER
        st[name].paragraph_format.space_after = Pt(2)
font(st["Heading 1"], "Times New Roman", 13, bold=True, color=(0, 0, 0))
st["Heading 1"].paragraph_format.space_before = Pt(10)
st["Heading 1"].paragraph_format.space_after = Pt(3)
for name in ("Image Caption", "Table Caption", "Caption"):
    if name in st:
        font(st[name], "Arial", 9, color=(0, 0, 0), italic=False)
        st[name].paragraph_format.space_after = Pt(8)
if "Verbatim Char" in st:
    font(st["Verbatim Char"], "Courier New", 10)
# the authors on one line, as in the PDF
auth = [p for p in d.paragraphs if p.style.name == "Author"]
if len(auth) > 1:
    joined = "    ".join(p.text for p in auth)
    auth[0].runs[0].text = joined
    for r_ in auth[0].runs[1:]:
        r_.text = ""
    for p in auth[1:]:
        p._element.getparent().remove(p._element)
# table: merge the group headings pandoc repeats into one cell each, and
# the text one point smaller, like \small in the PDF
for t in d.tables:
    top = t.rows[0].cells
    i = 0
    while i < len(top):
        j = i
        while j + 1 < len(top) and top[j + 1].text == top[i].text and top[i].text.strip():
            j += 1
        if j > i:
            merged = top[i].merge(top[j])
            text = top[i].text
            for p in merged.paragraphs[1:]:
                p._element.getparent().remove(p._element)
            merged.paragraphs[0].runs[0].text = text
            for r_ in merged.paragraphs[0].runs[1:]:
                r_.text = ""
            merged.paragraphs[0].alignment = WD_ALIGN_PARAGRAPH.CENTER
        i = j + 1
    # column widths that fit the numbers without wrapping (6.9 in of text width),
    # and the whole table on one page
    widths = [0.75, 1.05, 0.72, 0.88, 0.82, 0.72, 0.6, 0.76, 0.6]
    if len(t.columns) == len(widths):
        t.autofit = False
        for row in t.rows:
            for cell, w in zip(row.cells, widths):
                cell.width = Inches(w)
        # Word reads the cell widths; LibreOffice and Google Docs read the grid
        W = "{http://schemas.openxmlformats.org/wordprocessingml/2006/main}"
        tbl = t._tbl
        for gc, w in zip(tbl.tblGrid.findall(W + "gridCol"), widths):
            gc.set(W + "w", str(int(w * 1440)))
        tblPr = tbl.tblPr
        tblW = tblPr.find(W + "tblW")
        if tblW is None:
            tblW = tblPr.makeelement(W + "tblW", {})
            tblPr.append(tblW)
        tblW.set(W + "type", "dxa")
        tblW.set(W + "w", str(int(sum(widths) * 1440)))
        layout = tblPr.find(W + "tblLayout")
        if layout is None:
            layout = tblPr.makeelement(W + "tblLayout", {})
            tblPr.append(layout)
        layout.set(W + "type", "fixed")
    for row in t.rows[:-1]:
        for cell in row.cells:
            for p in cell.paragraphs:
                p.paragraph_format.keep_with_next = True
    if "Table Grid" in st:
        t.style = st["Table Grid"]
    for row in t.rows:
        for cell in row.cells:
            for p in cell.paragraphs:
                p.paragraph_format.space_after = Pt(0)
                for r_ in p.runs:
                    r_.font.size = Pt(9)
                    r_.font.name = "Times New Roman"
d.save(OUT)
print("Wrote report/report.docx")
