#!/usr/bin/env bash
# build.sh - makes the report and the slides from a results folder:
#
#   report/report.pdf        the report (LaTeX, IEEE journal format); this is
#                            what gets handed in
#   report/report.docx       the same report as a Word file, in the JSSC
#                            paper's Word template (report/JSSC-template.docx)
#   slides/rocket-dot8.pptx  the presentation, on the ISSCC slide template,
#                            for PowerPoint or Google Slides
#
#   bash report/build.sh              uses results/ (what "make" wrote)
#   bash report/build.sh <folder>     uses another results folder
#
# report/figures.py turns the results into the table, the figures and one
# LaTeX macro per number (report/generated/), so every number in all three
# files comes from that run. Then LaTeX builds the PDF, report/to_docx.py
# converts the LaTeX to .docx (pandoc), hw/apr/render_gds.py renders the
# layout (GDS) for the slides, tools/waves.py draws the waveforms, and
# slides/build.py writes the deck.
#
# render_gds.py needs the Python package klayout. Without it, the deck uses
# the layout pictures already in report/generated/ (they are committed).
# tools/waves.py records one dot product on both simulated cores for the
# waveform slide; it needs the Rocket Verilog (make) and pywellen. Without
# them, the deck uses the committed slide_waves.png and waves.json.
#
# Needs: Python 3 with matplotlib, python-docx and python-pptx (and klayout,
# numpy and Pillow for the layout pictures); LaTeX with latexmk and the
# IEEEtran class (full TeX Live or MacTeX have both); pandoc; poppler (pdftoppm).
#   macOS:  brew install pandoc poppler && pip3 install python-docx python-pptx klayout
#   Ubuntu: sudo apt install pandoc poppler-utils texlive-publishers && pip3 install python-docx python-pptx klayout

set -euo pipefail
cd "$(dirname "$0")/.."
python3 report/figures.py "${1:-results}"
( cd report && latexmk -pdf -interaction=nonstopmode -halt-on-error report.tex && latexmk -c report.tex )
echo "Wrote report/report.pdf"
python3 report/to_docx.py
if python3 -c "import klayout.db, numpy, PIL" 2>/dev/null; then
    python3 hw/apr/render_gds.py
else
    echo "build.sh: no klayout for Python (pip3 install klayout); the slides use the layout pictures in report/generated/"
fi
if [ -f rocket/generated/dot8/RocketTop.sv ] && python3 -c "import pywellen" 2>/dev/null; then
    python3 tools/waves.py
else
    echo "build.sh: no rocket/generated/ (run make) or no pywellen (pip3 install pywellen); the slides use the waveforms in report/generated/"
fi
python3 slides/build.py "${1:-results}"
