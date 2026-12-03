#!/usr/bin/env python3
"""Draw the loop of cumulativeNruns.sh as a slide-sized flowchart with Graphviz.

Only the repeated steps are shown, from the loop start to the loop end.

Requirements:
    The Graphviz program (dot) on the PATH, and the Python package:
        pip install graphviz

Usage:
    python cumulativeNruns_flowchart.py               # writes cumulativeNruns_flowchart.pdf
    python cumulativeNruns_flowchart.py -f png        # writes a 300 dpi PNG
    python cumulativeNruns_flowchart.py --errors      # adds the error-handling steps
    python cumulativeNruns_flowchart.py --vertical    # top-to-bottom layout
"""

import argparse

from graphviz import Digraph

DARK = "#2C3E50"
GREEN = "#27AE60"
RED = "#E74C3C"
PURPLE = "#6C3483"

# One font size for every label: boxes, decisions, loop limits, and arrows.
FONTSIZE = "24"

FILL_DECISION = "#FEF9E7"
FILL_LOOP = "#E8DAEF"
FILL_PROCESS = "#D5F5E3"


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


def decision(g, name, label):
    g.node(name, label, shape="diamond", style="filled",
           fillcolor=FILL_DECISION, penwidth="1.8")


def process(g, name, label):
    g.node(name, label, shape="box", style="filled", fillcolor=FILL_PROCESS)


def predefined(g, name, label):
    g.node(name, predefined_label(label), shape="plain")


def yes(g, tail, head, label="Yes"):
    g.edge(tail, head, label=label, color=GREEN, fontcolor=GREEN)


def no(g, tail, head, label="No"):
    g.edge(tail, head, label=label, color=RED, fontcolor=RED)


def build(errors=False, vertical=False):
    g = Digraph("cumulativeNruns_loop", comment="Loop of cumulativeNruns.sh")
    g.attr(rankdir="TB" if vertical else "LR", nodesep="0.6", ranksep="0.8",
           fontname="Helvetica")
    g.attr("node", fontname="Helvetica", fontsize=FONTSIZE, color=DARK, penwidth="1.8",
           margin="0.25,0.15")
    g.attr("edge", fontname="Helvetica", fontsize=FONTSIZE, color=DARK, penwidth="1.8",
           arrowsize="1.4")

    # Loop limits: the steps between them repeat once per run
    g.node("loop_start", "LOOP START\nfor run = 1 to nruns", shape="trapezium",
           style="filled", fillcolor=FILL_LOOP, color=PURPLE, penwidth="2")
    g.node("loop_end", "LOOP END\nnext run", shape="invtrapezium",
           style="filled", fillcolor=FILL_LOOP, color=PURPLE, penwidth="2")

    # External programs
    predefined(g, "autoxds", "autoxds\nprocess one run")
    # Screening step: failed runs and deviant space groups are left out.
    process(g, "screen", "Screen runs 1 to run\nomit failed runs and\ndeviant space groups")
    predefined(g, "multiscale", "multiscale\nmerge accepted runs")

    decision(g, "d_run2", "run >= 2?")

    if errors:
        decision(g, "d_image", "First image\nexists?")
        decision(g, "d_axerr", "autoxds\nsucceeded?")
        process(g, "fail_img", "Log missing image")
        process(g, "fail_ax", "Log error")

        g.edge("loop_start", "d_image")
        yes(g, "d_image", "autoxds")
        no(g, "d_image", "fail_img")
        g.edge("fail_img", "loop_end", label="skip run")
        g.edge("autoxds", "d_axerr")
        yes(g, "d_axerr", "d_run2")
        no(g, "d_axerr", "fail_ax")
        g.edge("fail_ax", "d_run2")
    else:
        g.edge("loop_start", "autoxds")
        g.edge("autoxds", "d_run2")

    yes(g, "d_run2", "screen")
    g.edge("screen", "multiscale")
    no(g, "d_run2", "loop_end")
    g.edge("multiscale", "loop_end")

    # Back edge: the loop repeats once per run
    g.edge("loop_end", "loop_start", label="repeat until run = nruns", style="dashed",
           color=PURPLE, fontcolor=PURPLE, penwidth="2", constraint="false")
    return g


def main():
    parser = argparse.ArgumentParser(description="Draw the loop of cumulativeNruns.sh.")
    parser.add_argument("-o", "--output", default="cumulativeNruns_flowchart",
                        help="output file name without the extension")
    parser.add_argument("-f", "--format", default="pdf", choices=["pdf", "png", "tiff", "svg"],
                        help="output format (default: pdf)")
    parser.add_argument("--dpi", default="300", help="resolution for png and tiff")
    parser.add_argument("--errors", action="store_true",
                        help="include the error-handling steps")
    parser.add_argument("--vertical", action="store_true",
                        help="top-to-bottom layout (default is left-to-right)")
    parser.add_argument("--keep-dot", action="store_true",
                        help="keep the intermediate Graphviz source file")
    args = parser.parse_args()

    g = build(errors=args.errors, vertical=args.vertical)
    if args.format in ("png", "tiff"):
        g.attr(dpi=args.dpi)
    path = g.render(args.output, format=args.format, cleanup=not args.keep_dot)
    print(f"Wrote {path}")


if __name__ == "__main__":
    main()
