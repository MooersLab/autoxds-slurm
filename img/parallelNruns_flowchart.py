#!/usr/bin/env python3
"""Draw a slide-sized flowchart of parallelNruns.sh with Graphviz.

The variable number of parallel runs is shown between a fork bar and a join
bar, with an ellipsis between run 2 and run N.

Requirements:
    The Graphviz program (dot) on the PATH, and the Python package:
        pip install graphviz

Usage:
    python parallelNruns_flowchart.py             # writes parallelNruns_flowchart.pdf
    python parallelNruns_flowchart.py -f png      # writes a 300 dpi PNG
    python parallelNruns_flowchart.py --vertical  # top-to-bottom layout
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


PATHS = ("run1", "run2", "dots", "runN")


def bar(g, name, vertical):
    """Draw a fork or join bar, the flowchart symbol for parallel paths.

    The bar is a table with one cell per parallel path, so that each arrow
    meets the bar at its own point.
    """
    if vertical:
        cells = "".join(f'<TD PORT="{p}" WIDTH="150" HEIGHT="10"></TD>' for p in PATHS)
        rows = f"<TR>{cells}</TR>"
    else:
        rows = "".join(f'<TR><TD PORT="{p}" WIDTH="10" HEIGHT="95"></TD></TR>' for p in PATHS)
    g.node(name, f'<<TABLE BORDER="0" CELLBORDER="0" CELLSPACING="0" CELLPADDING="0" '
                 f'BGCOLOR="{PURPLE}">{rows}</TABLE>>', shape="plain")


def build(vertical=False):
    g = Digraph("parallelNruns", comment="Flowchart of parallelNruns.sh")
    g.attr(rankdir="TB" if vertical else "LR", nodesep="0.35", ranksep="0.8",
           fontname="Helvetica")
    g.attr("node", fontname="Helvetica", fontsize=FONTSIZE, color=DARK, penwidth="1.8",
           margin="0.25,0.15")
    g.attr("edge", fontname="Helvetica", fontsize=FONTSIZE, color=DARK, penwidth="1.8",
           arrowsize="1.4")

    g.node("start", "Start\nN runs", shape="ellipse", style="filled", fillcolor=FILL_START)

    # Fork and join bars enclose the paths that run at the same time.
    bar(g, "fork", vertical)
    bar(g, "join", vertical)

    # The parallel paths: run 1, run 2, an ellipsis, and run N.
    g.node("run1", predefined_label("autoxds\nrun 1"), shape="plain")
    g.node("run2", predefined_label("autoxds\nrun 2"), shape="plain")
    g.node("dots", ". . .", shape="plaintext", fontcolor=PURPLE)
    g.node("runN", predefined_label("autoxds\nrun N"), shape="plain")

    # Screening step: failed runs and deviant space groups are left out.
    g.node("screen", "Screen runs\nomit failed runs and\ndeviant space groups",
           shape="box", style="filled", fillcolor=FILL_PROCESS)
    g.node("merge", predefined_label("multiscale\nmerge accepted runs"), shape="plain")
    g.node("end", "End", shape="ellipse", style="filled", fillcolor=FILL_START)

    out_side, in_side = ("s", "n") if vertical else ("e", "w")
    g.edge("start", "fork", label="job array\n1 to N", fontcolor=PURPLE)
    for run in ("run1", "run2", "runN"):
        g.edge(f"fork:{run}:{out_side}", run)
        g.edge(run, f"join:{run}:{in_side}")
    # Dotted lines through the ellipsis stand for runs 3 to N - 1.
    g.edge(f"fork:dots:{out_side}", "dots", style="dotted", arrowhead="none", color=PURPLE)
    g.edge("dots", f"join:dots:{in_side}", style="dotted", arrowhead="none", color=PURPLE)

    g.edge("join", "screen", label="wait for\nall runs", fontcolor=PURPLE)
    g.edge("screen", "merge")
    g.edge("merge", "end")
    return g


def main():
    parser = argparse.ArgumentParser(description="Draw the flowchart of parallelNruns.sh.")
    parser.add_argument("-o", "--output", default="parallelNruns_flowchart",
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
