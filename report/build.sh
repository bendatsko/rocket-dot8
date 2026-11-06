#!/usr/bin/env bash
# build.sh - makes report/report.pdf from a results folder.
#
#   bash report/build.sh              uses results/ (what "make" wrote)
#   bash report/build.sh <folder>     uses another results folder
#
# report/figures.py turns the results into the table, the figures and one
# LaTeX macro per number (report/generated/), so every number in the report
# comes from that run. Then LaTeX builds the PDF.
# Needs Python 3 with matplotlib, and LaTeX with latexmk (TeX Live or MacTeX).

set -euo pipefail
cd "$(dirname "$0")/.."
python3 report/figures.py "${1:-results}"
cd report
latexmk -pdf -interaction=nonstopmode -halt-on-error report.tex
latexmk -c report.tex
echo "Wrote report/report.pdf"
