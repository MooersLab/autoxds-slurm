#!/usr/bin/env python3
"""Draw a slide-sized flowchart of the processing of one run with autoxds.

Requirements:
    The Graphviz program (dot) on the PATH, and the Python package:
        pip install graphviz

Usage:
    python oneRun_flowchart.py             # writes oneRun_flowchart.pdf
    python oneRun_flowchart.py -f png      # writes a 300 dpi PNG
    python oneRun_flowchart.py --vertical  # top-to-bottom layout
"""

import argparse

from graphviz import Digraph

DARK = "#2C3E50"
PURPLE = "#6C3483"

# One font size for every label.
FONTSIZE = "24"

FILL_PROCESS = "#D5F5E3"
FILL_START = "#F2F3F4"


def predefined_label(text, pad=14, bar=14):
    """Return an HTML-like label for a predefined process symbol.

    Graphviz has no built-in shape for the rectangle with double side bars,
    so the symbol is drawn as a one-row table with two vertical rules.
    """
    body = text.replace("\n", "<BR/>")
    body = f'<FONT POINT-SIZE="{FONTSIZE}">{body}</FONT>'
    return (
        f'<<TABLE BORDER="1" CELLBORDER="0" CELLSPACING="0" CELLPADDING="0" '
        f'BGCOLOR="{FILL_PROCESS}" COLOR="{DARK}"><TR>'
        f'<TD WIDTH="{bar}"> </TD><VR/>'
        f'<TD CELLPADDING="{pad}">{body}</TD>'
        f'<VR/><TD WIDTH="{bar}"> </TD>'
        f"</TR></TABLE>>"
    )


def build(vertical=False):
    g = Digraph("oneRun", comment="Flowchart of one run with autoxds")
    g.attr(rankdir="TB" if vertical else "LR", nodesep="0.35", ranksep="0.8",
           fontname="Helvetica")
    g.attr("node", fontname="Helvetica", fontsize=FONTSIZE, color=DARK, penwidth="1.8",
           margin="0.25,0.15")
    g.attr("edge", fontname="Helvetica", fontsize=FONTSIZE, color=DARK, penwidth="1.8",
           arrowsize="1.4")

    g.node("start", "Start\none run", shape="ellipse", style="filled", fillcolor=FILL_START)
    g.node("autoxds", predefined_label("autoxds\nindex, integrate,\nand scale"), shape="plain")
    g.node("out", "Output in\n<stem>_<run>_xds", shape="parallelogram", style="filled", margin="0.02,0.1",
           fillcolor="#D6EAF8")
    g.node("end", "End", shape="ellipse", style="filled", fillcolor=FILL_START)

    g.edge("start", "autoxds", label="sbatch", fontcolor=PURPLE)
    g.edge("autoxds", "out")
    g.edge("out", "end")
    return g


def main():
    parser = argparse.ArgumentParser(description="Draw the flowchart of one run with autoxds.")
    parser.add_argument("-o", "--output", default="oneRun_flowchart",
                        help="output file name without the extension")
    parser.add_argument("-f", "--format", default="pdf", choices=["pdf", "png", "tiff", "svg"],
                        help="output format (default: pdf)")
    parser.add_argument("--dpi", default="300", help="resolution for png and tiff")
    parser.add_argument("--vertical", action="store_true",
                        help="top-to-bottom layout (default is left-to-right)")
    parser.add_argument("--keep-dot", action="store_true",
                        help="keep the intermediate Graphviz source file")
    args = parser.parse_args()

    g = build(vertical=args.vertical)
    if args.format in ("png", "tiff"):
        g.attr(dpi=args.dpi)
    path = g.render(args.output, format=args.format, cleanup=not args.keep_dot)
    print(f"Wrote {path}")


if __name__ == "__main__":
    main()
