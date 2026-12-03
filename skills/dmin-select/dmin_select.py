#!/usr/bin/env python3
"""Choose the high-resolution limit from the results of oneRunDminFind.sh.

The script reads the AIMLESS summary table of every resolution test in a
dminFind folder, applies the resolution criteria of the user, and selects the
test that meets every criterion at the highest resolution.

The numbers are always handled by this script. A language model is used only
for two optional jobs, both through a local Ollama server:

1. to turn criteria written in plain English into the structured form, and
2. to write a short commentary on the result.

Neither job can change the selection. The structured criteria are validated
and printed, and a commentary that contains a number that is not in the data
is discarded.

Usage:
    dmin_select.py FOLDER --criteria "cc_half >= 0.30, i_over_sigma >= 1.5"
    dmin_select.py FOLDER --criteria "keep I over sigma above two" \\
        --model llama3.1:8b --ollama-host http://127.0.0.1:11434

Only the Python standard library is needed.
"""

import argparse
import glob
import json
import os
import re
import sys
import urllib.error
import urllib.request

# ---------------------------------------------------------------------------
# Statistics that can be used in a criterion
# ---------------------------------------------------------------------------
# name: (label in the report, pattern at the start of the line in the AIMLESS
#        summary table, True when a larger value is better, lowest and highest
#        sensible threshold)
STATISTICS = {
    "cc_half": ("CC(1/2)", r"^Mn\(I\) half-set correlation CC\(1/2\)", True, 0.0, 1.0),
    "i_over_sigma": ("I/sd(I)", r"^Mean\(\(I\)/sd\(I\)\)", True, 0.0, 1000.0),
    "completeness": ("Compl(%)", r"^Completeness", True, 0.0, 100.0),
    "multiplicity": ("Mult", r"^Multiplicity", True, 0.0, 10000.0),
    "rmeas": ("Rmeas", r"^Rmeas \(all I\+ & I-\)", False, 0.0, 100.0),
    "rpim": ("Rpim", r"^Rpim \(all I\+ & I-\)", False, 0.0, 100.0),
    "rmerge": ("Rmerge", r"^Rmerge\s+\(all I\+ and I-\)", False, 0.0, 100.0),
}

# Other spellings that people use for the statistics. Spaces, underscores,
# braces, and angle brackets are removed before the lookup.
ALIASES = {
    "cc_half": ["cchalf", "cc1/2", "cc(1/2)", "cc12", "cc", "cc0.5", "halfsetcc",
                "halfsetcorrelation"],
    "i_over_sigma": ["ioversigma", "i/sigma", "i/sig", "i/sigi", "i/sigma(i)", "i/sig(i)",
                     "i/sd", "i/sd(i)", "isigma", "isig", "isigi", "i/σ", "i/σ(i)",
                     "signaltonoise", "mn(i/sd)", "meani/sigma", "meani/sd(i)"],
    "completeness": ["completeness", "compl", "complete"],
    "multiplicity": ["multiplicity", "mult", "redundancy"],
    "rmeas": ["rmeas", "r-meas"],
    "rpim": ["rpim", "r-pim", "rp.i.m."],
    "rmerge": ["rmerge", "r-merge", "rsym"],
}

SHELLS = ("outer", "overall", "inner")
OPERATORS = (">=", "<=", ">", "<")

DEFAULT_CRITERIA = "cc_half >= 0.30"


class UsageError(Exception):
    """A problem with the input that the user can fix."""


# ---------------------------------------------------------------------------
# Reading the AIMLESS summary tables
# ---------------------------------------------------------------------------
def to_number(text):
    try:
        return float(text)
    except ValueError:
        return None


def parse_summary(text):
    """Return the statistics of one AIMLESS summary table.

    The result maps each statistic to a dictionary with the keys overall,
    inner, and outer. A value that is missing from the table is None.
    """
    stats = {}
    for name, (_label, pattern, _larger, _low, _high) in STATISTICS.items():
        stats[name] = {"overall": None, "inner": None, "outer": None}
        for line in text.splitlines():
            if re.search(pattern, line.strip()):
                fields = line.split()
                if len(fields) >= 3:
                    stats[name] = {
                        "overall": to_number(fields[-3]),
                        "inner": to_number(fields[-2]),
                        "outer": to_number(fields[-1]),
                    }
                break

    dmin = None
    for line in text.splitlines():
        if line.strip().startswith("High resolution limit"):
            fields = line.split()
            if len(fields) >= 3:
                dmin = to_number(fields[-3])
            break

    # The estimates of the limit that AIMLESS prints for all of the data.
    estimates = {}
    in_overall = False
    for line in text.splitlines():
        if line.startswith("Estimates of resolution limits"):
            in_overall = "overall" in line
            continue
        if in_overall:
            match = re.search(r"from (.+?)\s*>\s*([0-9.]+):\s*limit =\s*([0-9.]+)A", line)
            if match:
                what = "cc_half" if "CC(1/2)" in match.group(1) else "i_over_sigma"
                estimates["%s > %s" % (what, match.group(2))] = float(match.group(3))
            elif line.strip() == "" and estimates:
                in_overall = False
    return {"stats": stats, "dmin": dmin, "estimates": estimates}


def summary_block(text):
    """Return the lines between SUMMARY_BEGIN and SUMMARY_END of an AIMLESS log."""
    lines = []
    inside = False
    for line in text.splitlines():
        if "SUMMARY_BEGIN" in line:
            inside = True
        if inside:
            lines.append(line)
        if "SUMMARY_END" in line and inside:
            break
    return "\n".join(lines)


def read_tests(folder):
    """Find the resolution tests in a dminFind folder.

    Summary files named <stem>aimlessRun<run>_<limit>A_Summary.txt are read
    first. When there are none, the AIMLESS logs in the subfolders named
    <stem>_<run>_<limit>A_xds are read. Folders that end in _old are ignored.
    """
    tests = {}
    for path in sorted(glob.glob(os.path.join(folder, "*aimlessRun*_*A_Summary.txt"))):
        match = re.search(r"_([0-9]+(?:\.[0-9]+)?)A_Summary\.txt$", os.path.basename(path))
        if not match:
            continue
        with open(path, errors="replace") as handle:
            text = handle.read()
        tests[match.group(1)] = (path, text)

    if not tests:
        for directory in sorted(glob.glob(os.path.join(folder, "*_*A_xds"))):
            match = re.search(r"_([0-9]+(?:\.[0-9]+)?)A_xds$", os.path.basename(directory))
            if not match:
                continue
            logs = sorted(glob.glob(os.path.join(directory, "*_aimless.log")))
            if not logs:
                tests[match.group(1)] = (directory, "")
                continue
            with open(logs[0], errors="replace") as handle:
                text = summary_block(handle.read())
            tests[match.group(1)] = (logs[0], text)

    # A test whose folder exists but which has no summary table has failed.
    for directory in glob.glob(os.path.join(folder, "*_*A_xds")):
        match = re.search(r"_([0-9]+(?:\.[0-9]+)?)A_xds$", os.path.basename(directory))
        if match and match.group(1) not in tests:
            tests[match.group(1)] = (directory, "")

    results = []
    for label, (source, text) in tests.items():
        parsed = parse_summary(text) if text.strip() else None
        ok = bool(parsed) and any(
            values["outer"] is not None for values in parsed["stats"].values())
        results.append({
            "label": label,
            "requested": float(label),
            "source": source,
            "ok": ok,
            "dmin": parsed["dmin"] if ok and parsed["dmin"] is not None else float(label),
            "stats": parsed["stats"] if ok else {},
            "estimates": parsed["estimates"] if ok else {},
        })
    results.sort(key=lambda test: (-test["requested"], test["label"]))
    return results


# ---------------------------------------------------------------------------
# Criteria
# ---------------------------------------------------------------------------
def squeeze(text):
    return re.sub(r"[\s_{}<>]", "", text.lower())


def lookup_statistic(text):
    key = squeeze(text)
    for name in STATISTICS:
        if key == squeeze(name):
            return name
    for name, aliases in ALIASES.items():
        if key in [squeeze(alias) for alias in aliases]:
            return name
    return None


def make_criterion(statistic, operator, value, shell="outer"):
    """Validate one criterion and return it in the structured form."""
    name = lookup_statistic(str(statistic))
    if name is None:
        raise UsageError("unknown statistic '%s'. Use one of: %s"
                         % (statistic, ", ".join(STATISTICS)))
    _label, _pattern, larger, low, high = STATISTICS[name]
    operator = str(operator).strip().replace("≥", ">=").replace("≤", "<=")
    if operator in ("=", "=="):
        # A bare threshold such as "I/sigma = 2" means "at least" for a
        # statistic where larger is better and "at most" for an R factor.
        operator = ">=" if larger else "<="
    if operator not in OPERATORS:
        raise UsageError("unknown operator '%s' for %s" % (operator, name))
    try:
        value = float(value)
    except (TypeError, ValueError):
        raise UsageError("the threshold for %s must be a number, got '%s'" % (name, value))
    note = ""
    if name == "completeness" and 0 < value <= 1:
        value *= 100.0
        note = "read as a fraction and converted to percent"
    if not low <= value <= high:
        raise UsageError("the threshold %g for %s is outside the range %g to %g"
                         % (value, name, low, high))
    shell = str(shell or "outer").strip().lower()
    if shell in ("outer shell", "outershell", "highest", "highest shell", "last"):
        shell = "outer"
    if shell in ("all", "all data", "overall data"):
        shell = "overall"
    if shell in ("inner shell", "innershell", "lowest"):
        shell = "inner"
    if shell not in SHELLS:
        raise UsageError("unknown shell '%s' for %s. Use outer, overall, or inner"
                         % (shell, name))
    return {"statistic": name, "operator": operator, "value": value, "shell": shell,
            "note": note}


def parse_structured(text):
    """Parse criteria such as "cc_half >= 0.30, i/sigma >= 1.5 (outer)".

    Return the list of criteria, or None when the text is not in this form.
    """
    parts = [part.strip() for part in re.split(r",|;|&|\band\b", text, flags=re.I)]
    parts = [part for part in parts if part]
    if not parts:
        return None
    criteria = []
    for part in parts:
        shell = "outer"
        for word in SHELLS:
            pattern = r"\(?\b%s\b(?:\s+shell)?\)?" % word
            if re.search(pattern, part, flags=re.I):
                shell = word
                part = re.sub(pattern, " ", part, flags=re.I)
        match = re.match(r"^\s*(.+?)\s*(>=|<=|≥|≤|==|=|>|<)\s*([0-9]*\.?[0-9]+)\s*%?\s*$", part)
        if not match:
            return None
        if lookup_statistic(match.group(1)) is None:
            return None
        criteria.append(make_criterion(match.group(1), match.group(2), match.group(3), shell))
    return criteria


def describe(criterion):
    label = STATISTICS[criterion["statistic"]][0]
    return "%s %s %g in the %s%s" % (
        label, criterion["operator"], criterion["value"],
        "outer shell" if criterion["shell"] == "outer"
        else "inner shell" if criterion["shell"] == "inner" else "data overall",
        " (%s)" % criterion["note"] if criterion.get("note") else "")


# ---------------------------------------------------------------------------
# The language model, through a local Ollama server
# ---------------------------------------------------------------------------
def ask_model(host, model, prompt, json_format=False, timeout=900):
    payload = {"model": model, "prompt": prompt, "stream": False,
               "options": {"temperature": 0}}
    if json_format:
        payload["format"] = "json"
    request = urllib.request.Request(
        host.rstrip("/") + "/api/generate",
        data=json.dumps(payload).encode("utf-8"),
        headers={"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            reply = json.loads(response.read().decode("utf-8"))
    except (urllib.error.URLError, OSError, ValueError) as error:
        raise UsageError("the Ollama server at %s did not answer for the model %s: %s"
                         % (host, model, error))
    if "error" in reply:
        raise UsageError("Ollama reported an error for the model %s: %s"
                         % (model, reply["error"]))
    return reply.get("response", "")


def criteria_from_model(host, model, skill, text):
    """Ask the model to turn plain English into the structured criteria."""
    prompt = (
        skill + "\n\n"
        "# Task\n\n"
        "Follow the section \"Interpreting the criteria\" of the skill above. "
        "Convert the criteria of the user into JSON. Reply with JSON only, in "
        "this form:\n"
        '{"criteria": [{"statistic": "cc_half", "operator": ">=", "value": 0.30, '
        '"shell": "outer"}]}\n\n'
        "Allowed statistics: " + ", ".join(STATISTICS) + ".\n"
        "Allowed operators: >=, <=, >, <.\n"
        "Allowed shells: outer, overall, inner. Use outer when the user names no shell.\n"
        "Do not add a criterion that the user did not ask for.\n\n"
        "Criteria of the user: " + text + "\n")
    last_error = None
    for _attempt in range(2):
        reply = ask_model(host, model, prompt, json_format=True)
        try:
            data = json.loads(reply)
            items = data["criteria"]
            if not isinstance(items, list) or not items:
                raise ValueError("the list of criteria is empty")
            return [make_criterion(item.get("statistic"), item.get("operator"),
                                   item.get("value"), item.get("shell", "outer"))
                    for item in items]
        except (ValueError, KeyError, TypeError, AttributeError, UsageError) as error:
            last_error = error
    raise UsageError(
        "the model %s could not turn the criteria into the structured form (%s). "
        "Write them like this: cc_half >= 0.30, i_over_sigma >= 1.5" % (model, last_error))


def numbers_in(text):
    cleaned = re.sub(r"CC\s*\(?\s*1\s*/\s*2\s*\)?", " ", text)
    cleaned = re.sub(r"I\s*/\s*sd\s*\(I\)", " ", cleaned)
    return [float(token) for token in re.findall(r"(?<![A-Za-z])[0-9]+(?:\.[0-9]+)?", cleaned)]


def commentary_from_model(host, model, skill, facts):
    """Ask the model for a short commentary, and check its numbers."""
    prompt = (
        skill + "\n\n"
        "# Task\n\n"
        "Follow the section \"Writing the commentary\" of the skill above. "
        "The selection below was made by a program and is final. Write a "
        "commentary of at most 120 words for a crystallographer. Explain why "
        "the selected limit was chosen and which criterion stops the next "
        "higher resolution. Use only numbers that appear in the data below. "
        "Do not use lists or headings.\n\n"
        "# Data\n\n" + facts + "\n")
    reply = ask_model(host, model, prompt).strip()
    allowed = numbers_in(facts)
    for number in numbers_in(reply):
        if not any(abs(number - known) < 1e-9 for known in allowed):
            return None, ("The commentary of the model was discarded, because it "
                          "contained the number %g, which is not in the data." % number)
    if not reply:
        return None, "The model returned no commentary."
    return reply, None


# ---------------------------------------------------------------------------
# Selection
# ---------------------------------------------------------------------------
def compare(value, operator, threshold):
    if value is None:
        return False
    if operator == ">=":
        return value >= threshold
    if operator == "<=":
        return value <= threshold
    if operator == ">":
        return value > threshold
    return value < threshold


def shortfall(value, operator, threshold):
    """How far a value misses its threshold, as a fraction of the threshold."""
    if value is None:
        return 1.0
    if compare(value, operator, threshold):
        return 0.0
    scale = abs(threshold) if threshold else 1.0
    return abs(value - threshold) / scale


def evaluate(tests, criteria):
    for test in tests:
        test["checks"] = []
        test["score"] = 0.0
        if not test["ok"]:
            test["passes"] = False
            test["score"] = float(len(criteria))
            continue
        for criterion in criteria:
            value = test["stats"][criterion["statistic"]][criterion["shell"]]
            passed = compare(value, criterion["operator"], criterion["value"])
            test["checks"].append({"criterion": criterion, "value": value, "passed": passed})
            test["score"] += shortfall(value, criterion["operator"], criterion["value"])
        test["passes"] = all(check["passed"] for check in test["checks"])


def select(tests):
    """Return the chosen test and whether it meets every criterion."""
    usable = [test for test in tests if test["ok"]]
    if not usable:
        return None, False
    passing = [test for test in usable if test["passes"]]
    if passing:
        # The highest resolution is the smallest limit in Angstroms.
        return min(passing, key=lambda test: (test["dmin"], test["requested"])), True
    # No test meets every criterion. Take the one that misses by the least,
    # and among equals the one at the highest resolution.
    return min(usable, key=lambda test: (round(test["score"], 9), test["dmin"])), False


# ---------------------------------------------------------------------------
# Report
# ---------------------------------------------------------------------------
def cell(value, digits=3):
    if value is None:
        return "NA"
    return ("%." + str(digits) + "f") % value


def build_report(folder, tests, criteria, chosen, meets, source_of_criteria):
    lines = []
    lines.append("Selection of the high-resolution limit")
    lines.append("Folder: %s" % os.path.abspath(folder))
    lines.append("")
    lines.append("Criteria (%s):" % source_of_criteria)
    for number, criterion in enumerate(criteria, 1):
        lines.append("  %d. %s" % (number, describe(criterion)))
    lines.append("")
    lines.append("The statistics are for the outer shell, except Mult, which is for all data.")
    header = "%-8s %-8s %-7s %8s %8s %8s %9s %7s  %s" % (
        "Test(A)", "Dmin(A)", "Status", "CC(1/2)", "I/sd(I)", "Rmeas", "Compl(%)", "Mult",
        "Criteria")
    lines.append(header)
    for test in tests:
        if not test["ok"]:
            lines.append("%-8s %-8s %-7s %8s %8s %8s %9s %7s  %s" % (
                test["label"], "NA", "failed", "NA", "NA", "NA", "NA", "NA", "not tested"))
            continue
        stats = test["stats"]
        failed = [STATISTICS[check["criterion"]["statistic"]][0]
                  for check in test["checks"] if not check["passed"]]
        verdict = "all met" if test["passes"] else "fails " + ", ".join(failed)
        lines.append("%-8s %-8s %-7s %8s %8s %8s %9s %7s  %s" % (
            test["label"], cell(test["dmin"], 2), "ok",
            cell(stats["cc_half"]["outer"]), cell(stats["i_over_sigma"]["outer"], 1),
            cell(stats["rmeas"]["outer"]), cell(stats["completeness"]["outer"], 1),
            cell(stats["multiplicity"]["overall"], 1), verdict))
    lines.append("")

    usable = [test for test in tests if test["ok"]]
    if chosen is None:
        lines.append("Result: no test has a summary table, so no limit can be selected.")
        return "\n".join(lines)

    highest = min(usable, key=lambda test: test["dmin"])
    if meets:
        lines.append("Result: %s A. This is the highest resolution tested that meets "
                     "every criterion." % chosen["label"])
        if chosen is highest:
            lines.append("Note: this is the highest resolution in the search, so the true "
                         "limit may lie beyond it. Repeat the search with a higher end limit.")
    else:
        lines.append("Result: no test meets every criterion.")
        lines.append("Closest: %s A, which misses by the least." % chosen["label"])
        for check in chosen["checks"]:
            if not check["passed"]:
                lines.append("  It fails %s, with a value of %s."
                             % (describe(check["criterion"]), cell(check["value"])))
        lowest = max(usable, key=lambda test: test["dmin"])
        if chosen is lowest:
            lines.append("Note: this is the lowest resolution in the search. Repeat the "
                         "search at lower resolution.")

    if highest["estimates"]:
        lines.append("")
        lines.append("Estimates that AIMLESS printed for the %s A test, for comparison:"
                     % highest["label"])
        for what, limit in sorted(highest["estimates"].items()):
            name, threshold = what.split(" > ")
            lines.append("  %s > %s for all data: %.2f A"
                         % (STATISTICS[name][0], threshold, limit))
    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser(
        description="Choose the high-resolution limit from a dminFind folder.")
    parser.add_argument("folder", help="folder written by oneRunDminFind.sh")
    parser.add_argument("--criteria", default=DEFAULT_CRITERIA,
                        help='criteria, for example "cc_half >= 0.30, i_over_sigma >= 1.5". '
                             "Plain English needs --model. Default: " + DEFAULT_CRITERIA)
    parser.add_argument("--model", default="",
                        help="Ollama model for plain-English criteria and the commentary")
    parser.add_argument("--ollama-host", default=os.environ.get("OLLAMA_URL",
                                                                "http://127.0.0.1:11434"),
                        help="address of the Ollama server")
    parser.add_argument("--skill", default=os.path.join(os.path.dirname(
        os.path.abspath(__file__)), "SKILL.md"), help="path to the SKILL.md file")
    parser.add_argument("--no-commentary", action="store_true",
                        help="do not ask the model for a commentary")
    parser.add_argument("--output", default="dminSelect_report.txt",
                        help="name of the report file, written in the folder")
    args = parser.parse_args()

    try:
        if not os.path.isdir(args.folder):
            raise UsageError("folder %s not found" % args.folder)
        tests = read_tests(args.folder)
        if not tests:
            raise UsageError(
                "no resolution tests found in %s. Expected files named "
                "<stem>aimlessRun<run>_<limit>A_Summary.txt or folders named "
                "<stem>_<run>_<limit>A_xds" % args.folder)

        skill = ""
        if args.model:
            if not os.path.isfile(args.skill):
                raise UsageError("skill file %s not found" % args.skill)
            with open(args.skill) as handle:
                skill = handle.read()

        criteria = parse_structured(args.criteria)
        source = "given in the structured form"
        if criteria is None:
            if not args.model:
                raise UsageError(
                    "the criteria '%s' are not in the structured form, and no model was "
                    "given to interpret them. Write them like this: "
                    "cc_half >= 0.30, i_over_sigma >= 1.5" % args.criteria)
            criteria = criteria_from_model(args.ollama_host, args.model, skill, args.criteria)
            source = "interpreted by the model %s from: %s" % (args.model, args.criteria)

        evaluate(tests, criteria)
        chosen, meets = select(tests)
        report = build_report(args.folder, tests, criteria, chosen, meets, source)

        if args.model and not args.no_commentary and chosen is not None:
            commentary, problem = commentary_from_model(
                args.ollama_host, args.model, skill, report)
            report += "\n\n"
            if commentary:
                report += ("Commentary by the model %s (the selection above was made by "
                           "the program, not by the model):\n%s" % (args.model, commentary))
            else:
                report += problem
    except UsageError as error:
        print("dmin_select.py: %s" % error, file=sys.stderr)
        return 2

    print(report)
    with open(os.path.join(args.folder, args.output), "w") as handle:
        handle.write(report + "\n")
    result = {
        "folder": os.path.abspath(args.folder),
        "criteria": criteria,
        "criteria_source": source,
        "selected_limit": chosen["label"] if chosen else None,
        "meets_all_criteria": meets,
        "tests": [{"limit": test["label"], "ok": test["ok"], "dmin": test["dmin"],
                   "passes": test.get("passes", False),
                   "outer_shell": {name: values["outer"]
                                   for name, values in test["stats"].items()}}
                  for test in tests],
    }
    json_name = os.path.splitext(args.output)[0] + ".json"
    with open(os.path.join(args.folder, json_name), "w") as handle:
        json.dump(result, handle, indent=2)
        handle.write("\n")
    print("\nWrote %s and %s in %s" % (args.output, json_name, os.path.abspath(args.folder)))

    if chosen is None or not meets:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
