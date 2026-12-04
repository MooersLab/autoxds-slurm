#!/usr/bin/env bash
#
# Tests for cumulativeNruns.sh, parallelNruns.sh, oneRunDminFind.sh,
# oneRunDminSelect.sh, the dmin-select skill, the single-run scripts in
# examples, the sbatch stand-in in mac, and the defaults on a Mac.
#
# The tests need neither SLURM, XDS, nor CCP4. Small stand-in programs
# replace sbatch, module, autoxds, multiscale, mtzdmp, solve_structure_lite,
# the SHELX programs, and the Ollama server, so the tests check the logic of the scripts: the
# argument checks, the calls that they make, the screening of the runs, and
# the exit codes.
#
# Usage:
#   bash tests/run_tests.sh        # run all tests
#   bash tests/run_tests.sh -v     # also show the output of each failed test

set -u

verbose=0
if [ "${1:-}" == "-v" ]; then
  verbose=1
fi

repo="$(cd "$(dirname "$0")/.." && pwd)"
CUMULATIVE="$repo/cumulativeNruns.sh"
PARALLEL="$repo/parallelNruns.sh"
DMINFIND="$repo/oneRunDminFind.sh"
DMINSELECT="$repo/oneRunDminSelect.sh"
SELECT="$repo/skills/dmin-select/dmin_select.py"
EXAMPLES="$repo/examples"
CELL='114.10 114.10 114.10 90.00 90.00 90.00'

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# Report the shell and the computer, because both matter for portability.
echo "Running with bash ${BASH_VERSION} on $(uname -s) $(uname -m)"
echo

pass=0
fail=0
out=""
status=0

# ---------------------------------------------------------------------------
# Stand-in programs
# ---------------------------------------------------------------------------
mkdir -p "$work/bin"

# autoxds: writes <root>_xds/<root>_xds.mtz holding a space group number.
# FAIL_RUNS lists runs that fail to index. ODD_RUNS lists runs that come
# out in space group 195 and not 198.
cat > "$work/bin/autoxds.sh" <<'STUB'
#!/usr/bin/env bash
echo "AUTOXDS $*" >> "$CALL_LOG"
img="$1"
root="${img%_00001.cbf}"
run="${root##*_}"
highres=1.50
prev=""
for arg in "$@"; do
  if [ "$prev" == "-highres" ]; then
    highres="$arg"
  fi
  prev="$arg"
done
mkdir -p "${root}_xds"
for r in ${FAIL_RUNS:-}; do
  if [ "$r" == "$run" ]; then
    echo "Autoindex failed catastrophically."
    exit
  fi
done
for h in ${FAIL_LIMITS:-}; do
  if [ "$h" == "$highres" ]; then
    echo "Autoindex failed catastrophically."
    exit
  fi
done
group=198
for r in ${ODD_RUNS:-}; do
  if [ "$r" == "$run" ]; then
    group=195
  fi
done
echo "$group" > "${root}_xds/${root}_xds.mtz"
echo truncate > "${root}_xds/${root}_truncate.mtz"
# A summary table in which CC(1/2) of the outer shell falls as the
# high-resolution limit is extended: 0.60 at 2.00 A and 0.10 at 1.50 A.
cc=$(awk -v h="$highres" 'BEGIN { printf "%.3f", h - 1.40 }')
# Mean I/sd(I) of the outer shell falls too: 6.0 at 2.00 A and 1.0 at 1.50 A.
isig=$(awk -v h="$highres" 'BEGIN { printf "%.1f", (h - 1.40) * 10 }')
cat > "${root}_xds/${root}_aimless.log" <<LOG
Lines before the summary table.
<!--SUMMARY_BEGIN--> \$TEXT:Result: \$\$ \$\$
Summary data for        Project: xtal Crystal: xtal Dataset: xtal

                                           Overall  InnerShell  OuterShell
Low resolution limit                       38.52     38.52      1.53
High resolution limit                       $highres      8.22      $highres

Rmerge  (within I+/I-)                     0.056     0.030     0.812
Rmeas (within I+/I-)                       0.060     0.032     0.870
Rmeas (all I+ & I-)                        0.064     0.031     0.901
Mean((I)/sd(I))                             15.2      45.1       $isig
Mn(I) half-set correlation CC(1/2)         0.999     0.999     $cc
Completeness                               99.9      99.8     98.7
Multiplicity                                6.5       6.2       6.6

Anomalous completeness                     99.5      99.0     97.0
Anomalous multiplicity                      3.4       3.3       3.4

Estimates of resolution limits: overall
   from half-dataset correlation CC(1/2) >  0.30: limit =  1.71A
   from Mn(I/sd) >  1.50:                         limit =  1.75A
\$\$ <!--SUMMARY_END-->
Lines after the summary table.
LOG
STUB

cat > "$work/bin/multiscale.sh" <<'STUB'
#!/usr/bin/env bash
echo "MULTISCALE $*" >> "$CALL_LOG"
mergedir=merge
while [ $# -gt 0 ]; do
  if [ "$1" == "-mergedir" ]; then
    mergedir="$2"
  fi
  shift
done
mkdir -p "$mergedir"
echo merged > "$mergedir/merge_aimless.mtz"
STUB

cat > "$work/bin/mtzdmp" <<'STUB'
#!/usr/bin/env bash
echo " * Space group = 'P x' (number     $(cat "$1"))"
STUB

# solve_structure_lite: records its call and writes the heavy atom sites.
cat > "$work/bin/solve_structure_lite" <<'STUB'
#!/usr/bin/env bash
echo "SOLVE $*" >> "$CALL_LOG"
mtz="$1"
dir="$(dirname "$mtz")"
name="$(basename "$mtz" _truncate.mtz)"
if [ -z "${SOLVE_FAILS:-}" ]; then
  echo sites > "$dir/${name}_fa.pdb"
fi
STUB

for program in shelxc shelxd shelxe; do
  printf '#!/usr/bin/env bash\nexit 0\n' > "$work/bin/$program"
done

# ollama: a stand-in for the Ollama program. "ollama serve" starts a small
# web server that answers like the real one. The reply to a request for JSON
# is STUB_CRITERIA_JSON, and the reply to any other request is STUB_COMMENTARY.
cat > "$work/bin/ollama" <<'STUB'
#!/usr/bin/env python3
import json
import os
import sys
import urllib.request
from http.server import BaseHTTPRequestHandler, HTTPServer

host = os.environ.get("OLLAMA_HOST", "127.0.0.1:11434")
log = os.environ["CALL_LOG"]
models = os.environ.get("STUB_MODELS", "llama3.1:8b").split()
command = sys.argv[1] if len(sys.argv) > 1 else ""


def record(text):
    with open(log, "a") as handle:
        handle.write(text + "\n")


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, data):
        body = json.dumps(data).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        self.reply({"models": [{"name": name} for name in models]})

    def do_POST(self):
        request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        wants_json = request.get("format") == "json"
        record("OLLAMA generate model=%s json=%s skill=%s" % (
            request.get("model"), wants_json,
            "Select the high-resolution limit" in request.get("prompt", "")))
        if wants_json:
            text = os.environ.get(
                "STUB_CRITERIA_JSON",
                '{"criteria": [{"statistic": "cc_half", "operator": ">=", "value": 0.3, '
                '"shell": "outer"}, {"statistic": "i_over_sigma", "operator": ">=", '
                '"value": 1.5}]}')
        else:
            text = os.environ.get("STUB_COMMENTARY",
                                  "The limit of 1.70 A was selected by the program.")
        self.reply({"response": text})


if command == "serve":
    record("OLLAMA serve")
    name, port = host.split(":")
    HTTPServer((name, int(port)), Handler).serve_forever()
elif command == "list":
    urllib.request.urlopen("http://%s/api/tags" % host, timeout=2).read()
    print(" ".join(models))
elif command == "show":
    sys.exit(0 if sys.argv[2] in models else 1)
elif command == "pull":
    record("OLLAMA pull %s" % sys.argv[2])
    sys.exit(0 if os.environ.get("STUB_PULL_OK") else 1)
STUB

cat > "$work/bin/sbatch" <<'STUB'
#!/usr/bin/env bash
echo "SBATCH mode=${PNR_MODE:-} friedel=${PNR_FRIEDEL:-} cell=${PNR_CELL:-} $*" >> "$CALL_LOG"
echo "4242;sooner"
STUB

# uname: the tests describe the behavior on the cluster unless they say
# otherwise, so the computer reports itself as Linux here, even when the
# tests are run on a Mac. The tests under "defaults on a Mac" replace this
# stand-in with one that reports a Mac.
cat > "$work/bin/uname" <<'STUB'
#!/usr/bin/env bash
case "${1:-}" in
  -m) echo x86_64 ;;
  *) echo Linux ;;
esac
STUB

chmod +x "$work/bin/"*

export PATH="$work/bin:$PATH"
export AUTOXDS="$work/bin/autoxds.sh"
export MULTISCALE="$work/bin/multiscale.sh"
export SOLVE="$work/bin/solve_structure_lite"
export CALL_LOG="$work/calls.log"

# module: a stand-in for the module command of the cluster. It is exported as
# a function so that the scripts under test inherit it.
module() {
  echo "MODULE $*" >> "$CALL_LOG"
  case "${2:-}" in
    XDS/missing|durin/missing|ccp4/missing|ollama/missing) return 1 ;;
  esac
}
export -f module

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

# fresh_data N: make an empty image directory with the first image of N runs.
fresh_data() {
  rm -rf "$work/data"
  mkdir -p "$work/data"
  local i
  for ((i = 1; i <= $1; i++)); do
    touch "$work/data/xtal_${i}_00001.cbf"
  done
  : > "$CALL_LOG"
  unset FAIL_RUNS ODD_RUNS PNR_MODE SLURM_JOB_ID SLURM_ARRAY_TASK_ID MAXPAR FRIEDEL PNR_FRIEDEL
  unset MERGE_EVERY MERGE_MAXPAR MERGEDIR MERGE_TIME XDS_MODULE DURIN_MODULE CCP4_MODULE LAST
  unset FAIL_LIMITS SOLVE_FAILS DMF_MODE CC_MIN OUTDIR OLLAMA_MODULE OLLAMA_HOST
  unset STUB_CRITERIA_JSON STUB_COMMENTARY STUB_MODELS STUB_PULL_OK PULL COMMENTARY
}

# run_it COMMAND...: run a command, keep its output and exit status.
run_it() {
  out="$("$@" 2>&1)"
  status=$?
}

check() {
  local name="$1"
  shift
  if "$@"; then
    pass=$((pass + 1))
    echo "ok    $name"
  else
    fail=$((fail + 1))
    echo "FAIL  $name"
    if [ "$verbose" -eq 1 ]; then
      echo "----- output -----"
      echo "$out"
      echo "----- calls -----"
      cat "$CALL_LOG"
      echo "-----------------"
    fi
  fi
}

status_is() { [ "$status" -eq "$1" ]; }
out_has() { echo "$out" | grep -q -- "$1"; }
log_has() { grep -q -- "$1" "$CALL_LOG"; }
log_lacks() { ! grep -q -- "$1" "$CALL_LOG"; }
log_count_is() { [ "$(grep -c -- "$1" "$CALL_LOG")" -eq "$2" ]; }

# set_pnr N: set the variables that parallelNruns.sh passes to its jobs.
set_pnr() {
  export PNR_STEM=xtal PNR_HIGHRES=1.50 PNR_SYMM=198 PNR_CELL="$CELL"
  export PNR_IMAGEDIR="$work/data" PNR_NRUNS="$1" PNR_NIMAGES=1800
  export PNR_MERGEDIR="runs1to$1"
}

# ---------------------------------------------------------------------------
# cumulativeNruns.sh
# ---------------------------------------------------------------------------
echo "cumulativeNruns.sh"

fresh_data 3
run_it bash "$CUMULATIVE" xtal 1.50 198
check "rejects too few arguments" status_is 2

fresh_data 3
run_it bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" three
check "rejects a number of runs that is not an integer" status_is 2

fresh_data 3
run_it bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/nowhere" 3
check "rejects a missing image directory" status_is 1

fresh_data 3
run_it bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 3
check "three good runs exit with status 0" status_is 0
check "autoxds is called once per run" log_count_is "^AUTOXDS" 3
check "the cell reaches autoxds as six words" log_has "-cell 114.10 114.10 114.10 90.00 90.00 90.00 -friedel true"
check "there is no merge after run 1" log_count_is "^MULTISCALE" 2
check "the first merge is one2 with runs 1 and 2" log_has "-mergedir one2 -friedel true -data xtal_1_xds -data xtal_2_xds$"
check "the second merge is one23 with runs 1 to 3" log_has "-mergedir one23 -friedel true -data xtal_1_xds -data xtal_2_xds -data xtal_3_xds$"
check "the screening report is saved in the merge directory" test -s "$work/data/one23/runs_screened.txt"

fresh_data 3
# shellcheck disable=SC2086
run_it bash "$CUMULATIVE" xtal 1.50 198 $CELL "$work/data" 3
check "accepts the cell split into six arguments" status_is 0

fresh_data 4
export FAIL_RUNS="3"
run_it bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 4
check "a run that fails to index gives exit status 1" status_is 1
check "the failed run is reported" out_has "run 3: OMITTED, no xtal_3_xds/xtal_3_xds.mtz"
check "the failed run is left out of the merge" log_has "-mergedir one234 -friedel true -data xtal_1_xds -data xtal_2_xds -data xtal_4_xds$"

fresh_data 4
export ODD_RUNS="2"
run_it bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 4
check "a deviant space group is reported" out_has "run 2: OMITTED, space group 195 differs from the reference 198"
check "the deviant run is left out of the merge" log_has "-mergedir one234 -friedel true -data xtal_1_xds -data xtal_3_xds -data xtal_4_xds$"
check "a tie goes to the requested space group" out_has "accepted 1 of 2 runs, reference space group 198"

fresh_data 18
run_it bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 18
check "the merge name for run 17 follows vale32.sh" log_has "-mergedir one234567891011121314151617 "
check "the merge name for run 18 follows vale32.sh" log_has "-mergedir one1718 "

fresh_data 3
rm "$work/data/xtal_2_00001.cbf"
run_it bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 3
check "a missing first image is reported" out_has "Run 2: first image xtal_2_00001.cbf not found"
check "a missing first image gives exit status 1" status_is 1

fresh_data 2
export FRIEDEL=false
run_it bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 2
check "FRIEDEL=false reaches autoxds" log_has "^AUTOXDS .* -friedel false$"
check "FRIEDEL=false reaches multiscale" log_has "^MULTISCALE .* -friedel false -data"
check "FRIEDEL=false leaves no -friedel true call" log_lacks "-friedel true"

fresh_data 2
export FRIEDEL=FALSE
run_it bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 2
check "FRIEDEL is not case sensitive" log_has "^AUTOXDS .* -friedel false$"

fresh_data 2
export FRIEDEL=maybe
run_it bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 2
check "rejects a FRIEDEL value that is not true or false" status_is 2
check "no run is processed after a bad FRIEDEL value" log_lacks "^AUTOXDS"

# ---------------------------------------------------------------------------
# parallelNruns.sh
# ---------------------------------------------------------------------------
echo
echo "parallelNruns.sh"

fresh_data 5
run_it bash "$PARALLEL" xtal 1.50 198 "$CELL" "$work/data"
check "rejects too few arguments" status_is 2

fresh_data 5
export SLURM_JOB_ID=1
run_it bash "$PARALLEL" xtal 1.50 198 "$CELL" "$work/data" 5
check "refuses to be submitted with sbatch" status_is 2
unset SLURM_JOB_ID

fresh_data 5
run_it bash "$PARALLEL" xtal 1.50 198 "$CELL" "$work/data" 5
check "submission exits with status 0" status_is 0
check "two jobs are submitted" log_count_is "^SBATCH" 2
check "the array has one task per run" log_has "mode=array .*--array=1-5 "
check "the merge job waits for the array" log_has "mode=merge .*--dependency=afterany:4242 "
check "the merge job has a 24 hour time limit by default" log_has "mode=merge .*--time=24:00:00 "
check "the autoxds tasks keep a 4 hour time limit by default" log_has "mode=array .*--time=04:00:00 "
check "the cell travels in the environment" log_has "cell=114.10 114.10 114.10 90.00 90.00 90.00 "

fresh_data 5
export MAXPAR=2
run_it bash "$PARALLEL" xtal 1.50 198 "$CELL" "$work/data" 5
check "MAXPAR limits the tasks that run at once" log_has "--array=1-5%2 "
unset MAXPAR

fresh_data 5
set_pnr 5
export PNR_MODE=array SLURM_ARRAY_TASK_ID=2
run_it bash "$PARALLEL"
check "an array task processes its own run" log_has "^AUTOXDS xtal_2_00001.cbf -end 1800 -highres 1.50 -symm 198 -cell 114.10"
check "a good array task exits with status 0" status_is 0

fresh_data 5
set_pnr 5
export PNR_MODE=array SLURM_ARRAY_TASK_ID=3 FAIL_RUNS="3"
run_it bash "$PARALLEL"
check "an array task that fails to index exits with status 1" status_is 1

fresh_data 5
set_pnr 5
export FAIL_RUNS="3" ODD_RUNS="4"
for task in 1 2 3 4 5; do
  PNR_MODE=array SLURM_ARRAY_TASK_ID=$task bash "$PARALLEL" > /dev/null 2>&1
done
export PNR_MODE=merge
run_it bash "$PARALLEL"
check "the merge reports the failed run" out_has "run 3: OMITTED, no xtal_3_xds/xtal_3_xds.mtz"
check "the merge reports the deviant run" out_has "run 4: OMITTED, space group 195 differs from the reference 198"
check "the merge uses only the accepted runs" log_has "-mergedir runs1to5 -friedel true -data xtal_1_xds -data xtal_2_xds -data xtal_5_xds$"
check "a merge with omitted runs exits with status 1" status_is 1
check "the merged file is still written" test -s "$work/data/runs1to5/merge_aimless.mtz"

fresh_data 3
run_it bash "$PARALLEL" xtal 1.50 198 "$CELL" "$work/data" 3
check "the jobs receive FRIEDEL=true by default" log_count_is "friedel=true " 2

fresh_data 3
export FRIEDEL=false
run_it bash "$PARALLEL" xtal 1.50 198 "$CELL" "$work/data" 3
check "the jobs receive FRIEDEL=false when it is set" log_count_is "friedel=false " 2

fresh_data 3
export FRIEDEL=maybe
run_it bash "$PARALLEL" xtal 1.50 198 "$CELL" "$work/data" 3
check "rejects a FRIEDEL value that is not true or false" status_is 2
check "no job is submitted after a bad FRIEDEL value" log_lacks "^SBATCH"

fresh_data 3
set_pnr 3
export PNR_FRIEDEL=false
for task in 1 2 3; do
  PNR_MODE=array SLURM_ARRAY_TASK_ID=$task bash "$PARALLEL" > /dev/null 2>&1
done
export PNR_MODE=merge
run_it bash "$PARALLEL"
check "an array task passes -friedel false to autoxds" log_count_is "^AUTOXDS .* -friedel false$" 3
check "the merge job passes -friedel false to multiscale" log_has "^MULTISCALE .* -friedel false -data"

fresh_data 5
run_it bash "$PARALLEL" xtal 1.50 198 "$CELL" "$work/data" 5
check "by default there is one merge, of all runs" log_has "mode=merge .*--array=5 "

fresh_data 5
export MERGE_TIME=02:00:00
run_it bash "$PARALLEL" xtal 1.50 198 "$CELL" "$work/data" 5
check "MERGE_TIME sets the time limit of the merge job" log_has "mode=merge .*--time=02:00:00 "
unset MERGE_TIME

fresh_data 5
export MERGE_EVERY=2
run_it bash "$PARALLEL" xtal 1.50 198 "$CELL" "$work/data" 5
check "MERGE_EVERY=2 merges after runs 2, 4, and the last run" log_has "mode=merge .*--array=2,4,5 "
check "the merge points are reported" out_has "Merges after runs: 2 4 5"

fresh_data 8
export MERGE_EVERY=4
run_it bash "$PARALLEL" xtal 1.50 198 "$CELL" "$work/data" 8
check "the final merge is not repeated when N is a multiple of Y" log_has "mode=merge .*--array=4,8 "

fresh_data 4
export MERGE_EVERY=1
run_it bash "$PARALLEL" xtal 1.50 198 "$CELL" "$work/data" 4
check "MERGE_EVERY=1 starts at run 2" log_has "mode=merge .*--array=2,3,4 "

fresh_data 5
export MERGE_EVERY=9
run_it bash "$PARALLEL" xtal 1.50 198 "$CELL" "$work/data" 5
check "MERGE_EVERY larger than N gives only the final merge" log_has "mode=merge .*--array=5 "

fresh_data 6
export MERGE_EVERY=2 MERGE_MAXPAR=1
run_it bash "$PARALLEL" xtal 1.50 198 "$CELL" "$work/data" 6
check "MERGE_MAXPAR limits the merges that run at once" log_has "mode=merge .*--array=2,4,6%1 "

fresh_data 5
export MERGE_EVERY=two
run_it bash "$PARALLEL" xtal 1.50 198 "$CELL" "$work/data" 5
check "rejects a MERGE_EVERY value that is not an integer" status_is 2
check "no job is submitted after a bad MERGE_EVERY value" log_lacks "^SBATCH"

fresh_data 5
set_pnr 5
for task in 1 2 3 4 5; do
  PNR_MODE=array SLURM_ARRAY_TASK_ID=$task bash "$PARALLEL" > /dev/null 2>&1
done
export PNR_MODE=merge SLURM_ARRAY_TASK_ID=2
run_it bash "$PARALLEL"
check "a merge task for run 2 merges only runs 1 and 2" log_has "-mergedir runs1to2 -friedel true -data xtal_1_xds -data xtal_2_xds$"
check "an early merge writes to its own directory" test -s "$work/data/runs1to2/merge_aimless.mtz"
export SLURM_ARRAY_TASK_ID=5 PNR_MERGEDIR=final
run_it bash "$PARALLEL"
check "the final merge uses the name in MERGEDIR" log_has "-mergedir final -friedel true -data xtal_1_xds .* -data xtal_5_xds$"

fresh_data 3
set_pnr 3
export FAIL_RUNS="1 2"
for task in 1 2 3; do
  PNR_MODE=array SLURM_ARRAY_TASK_ID=$task bash "$PARALLEL" > /dev/null 2>&1
done
export PNR_MODE=merge
run_it bash "$PARALLEL"
check "fewer than two accepted runs skips the merge" log_lacks "^MULTISCALE"

# ---------------------------------------------------------------------------
# The XDS, Durin, and CCP4 modules
# ---------------------------------------------------------------------------
echo
echo "XDS, Durin, and CCP4 modules"

fresh_data 2
run_it bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 2
check "cumulativeNruns.sh loads XDS/20260616" log_has "^MODULE load XDS/20260616$"
check "cumulativeNruns.sh loads durin/2026.08-GCCcore-14.3.0" log_has "^MODULE load durin/2026.08-GCCcore-14.3.0$"
check "cumulativeNruns.sh loads ccp4/9.0.005" log_has "^MODULE load ccp4/9.0.005$"
check "the modules are loaded in the order XDS, Durin, CCP4" bash -c "grep '^MODULE' '$CALL_LOG' | head -3 | tr '\n' ' ' | grep -q '^MODULE load XDS/20260616 MODULE load durin/2026.08-GCCcore-14.3.0 MODULE load ccp4/9.0.005 $'"

fresh_data 2
export XDS_MODULE=XDS/20270101
run_it bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 2
check "XDS_MODULE selects another version" log_has "^MODULE load XDS/20270101$"

fresh_data 2
export CCP4_MODULE=ccp4/9.1.000
run_it bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 2
check "CCP4_MODULE selects another version" log_has "^MODULE load ccp4/9.1.000$"
check "XDS keeps its default when only CCP4_MODULE is set" log_has "^MODULE load XDS/20260616$"

fresh_data 2
export DURIN_MODULE=durin/2027.01-GCCcore-15.1.0
run_it bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 2
check "DURIN_MODULE selects another version" log_has "^MODULE load durin/2027.01-GCCcore-15.1.0$"

fresh_data 2
export DURIN_MODULE=""
run_it bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 2
check "an empty DURIN_MODULE skips the Durin module" log_lacks "^MODULE load durin"
check "the other two modules are still loaded" log_count_is "^MODULE load" 2

fresh_data 2
export DURIN_MODULE=durin/missing
run_it bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 2
check "a Durin module that fails to load stops the job" status_is 1
check "no run is processed after a failed Durin module load" log_lacks "^AUTOXDS"

fresh_data 2
export XDS_MODULE=""
run_it bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 2
check "an empty XDS_MODULE skips the XDS module" log_lacks "^MODULE load XDS"
check "the CCP4 module is still loaded" log_has "^MODULE load ccp4/9.0.005$"

fresh_data 2
export CCP4_MODULE=""
run_it bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 2
check "an empty CCP4_MODULE skips the CCP4 module" log_lacks "^MODULE load ccp4"
check "the XDS module is still loaded" log_has "^MODULE load XDS/20260616$"

fresh_data 2
export XDS_MODULE="" DURIN_MODULE="" CCP4_MODULE=""
run_it bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 2
check "three empty values skip all of the modules" log_lacks "^MODULE"
check "the runs still proceed without the modules" log_count_is "^AUTOXDS" 2

fresh_data 2
export CCP4_MODULE=ccp4/missing
run_it bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 2
check "a CCP4 module that fails to load stops the job" status_is 1
check "no run is processed after a failed CCP4 module load" log_lacks "^AUTOXDS"

fresh_data 2
export XDS_MODULE=XDS/missing
run_it bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 2
check "a module that fails to load stops the job" status_is 1
check "no run is processed after a failed module load" log_lacks "^AUTOXDS"

fresh_data 3
set_pnr 3
export PNR_MODE=array SLURM_ARRAY_TASK_ID=1
run_it bash "$PARALLEL"
check "a parallelNruns.sh array task loads the XDS module" log_has "^MODULE load XDS/20260616$"
check "a parallelNruns.sh array task loads the Durin module" log_has "^MODULE load durin/2026.08-GCCcore-14.3.0$"
check "a parallelNruns.sh array task loads the CCP4 module" log_has "^MODULE load ccp4/9.0.005$"

fresh_data 3
set_pnr 3
for task in 1 2 3; do
  PNR_MODE=array SLURM_ARRAY_TASK_ID=$task bash "$PARALLEL" > /dev/null 2>&1
done
: > "$CALL_LOG"
export PNR_MODE=merge
run_it bash "$PARALLEL"
check "a parallelNruns.sh merge task loads the CCP4 module" log_has "^MODULE load ccp4/9.0.005$"

# ---------------------------------------------------------------------------
# Single-run scripts in examples
# ---------------------------------------------------------------------------
echo
echo "examples"

for script in oneRun oneRunSAD oneRunSAD2structure oneRunCL oneRunSADCL oneRunSAD2structureCL oneRunImageOnly; do
  run_it bash -n "$EXAMPLES/$script.sh"
  check "$script.sh has valid syntax" status_is 0
  run_it grep -q 'XDS_MODULE-XDS/20260616' "$EXAMPLES/$script.sh"
  check "$script.sh loads the XDS module" status_is 0
  run_it grep -q 'DURIN_MODULE-durin/2026.08-GCCcore-14.3.0' "$EXAMPLES/$script.sh"
  check "$script.sh loads the Durin module" status_is 0
  run_it grep -q 'CCP4_MODULE-ccp4/9.0.005' "$EXAMPLES/$script.sh"
  check "$script.sh loads the CCP4 module" status_is 0
done

fresh_data 2
run_it bash "$EXAMPLES/oneRunCL.sh" xtal 1.80 198 "$CELL" "$work/data" 2
check "oneRunCL.sh exits with status 0" status_is 0
check "oneRunCL.sh processes the requested run" log_has "^AUTOXDS xtal_2_00001.cbf -highres 1.80 -symm 198 -cell 114.10 114.10 114.10 90.00 90.00 90.00 -friedel true$"
check "oneRunCL.sh loads the XDS module" log_has "^MODULE load XDS/20260616$"
check "oneRunCL.sh loads the Durin module" log_has "^MODULE load durin/2026.08-GCCcore-14.3.0$"
check "oneRunCL.sh loads the CCP4 module" log_has "^MODULE load ccp4/9.0.005$"

fresh_data 2
# shellcheck disable=SC2086
run_it bash "$EXAMPLES/oneRunCL.sh" xtal 1.80 198 $CELL "$work/data" 1
check "oneRunCL.sh accepts the cell split into six arguments" log_has "^AUTOXDS xtal_1_00001.cbf -highres 1.80 "

fresh_data 2
export LAST=900
run_it bash "$EXAMPLES/oneRunCL.sh" xtal 1.80 198 "$CELL" "$work/data" 1
check "LAST is passed to autoxds as -last" log_has "^AUTOXDS .* -friedel true -last 900$"

fresh_data 2
run_it bash "$EXAMPLES/oneRunCL.sh" xtal 1.80 198 "$CELL" "$work/data"
check "oneRunCL.sh rejects too few arguments" status_is 2

fresh_data 2
run_it bash "$EXAMPLES/oneRunCL.sh" xtal 1.80 198 "$CELL" "$work/data" one
check "oneRunCL.sh rejects a run number that is not an integer" status_is 2

fresh_data 2
run_it bash "$EXAMPLES/oneRunCL.sh" xtal 1.80 198 "$CELL" "$work/data" 5
check "oneRunCL.sh reports a missing first image" status_is 1

fresh_data 2
export FAIL_RUNS="1"
run_it bash "$EXAMPLES/oneRunCL.sh" xtal 1.80 198 "$CELL" "$work/data" 1
check "oneRunCL.sh exits with status 1 when indexing fails" status_is 1

fresh_data 2
run_it bash "$EXAMPLES/oneRunImageOnly.sh" "$work/data/xtal_2_00001.cbf"
check "oneRunImageOnly.sh exits with status 0" status_is 0
check "oneRunImageOnly.sh passes only the image name to autoxds" log_has "^AUTOXDS xtal_2_00001.cbf$"
check "oneRunImageOnly.sh loads the XDS module" log_has "^MODULE load XDS/20260616$"
check "oneRunImageOnly.sh loads the Durin module" log_has "^MODULE load durin/2026.08-GCCcore-14.3.0$"
check "oneRunImageOnly.sh loads the CCP4 module" log_has "^MODULE load ccp4/9.0.005$"

fresh_data 2
run_it bash -c "cd '$work/data' && bash '$EXAMPLES/oneRunImageOnly.sh' xtal_1_00001.cbf"
check "oneRunImageOnly.sh accepts an image name without a path" log_has "^AUTOXDS xtal_1_00001.cbf$"

fresh_data 2
export LAST=900
run_it bash "$EXAMPLES/oneRunImageOnly.sh" "$work/data/xtal_1_00001.cbf"
check "oneRunImageOnly.sh passes LAST to autoxds as -last" log_has "^AUTOXDS xtal_1_00001.cbf -last 900$"

fresh_data 2
run_it bash "$EXAMPLES/oneRunImageOnly.sh"
check "oneRunImageOnly.sh rejects a call without an argument" status_is 2

fresh_data 2
run_it bash "$EXAMPLES/oneRunImageOnly.sh" "$work/data/xtal_1_00001.cbf" 1.80
check "oneRunImageOnly.sh rejects a second argument" status_is 2

fresh_data 2
run_it bash "$EXAMPLES/oneRunImageOnly.sh" "$work/data/xtal_5_00001.cbf"
check "oneRunImageOnly.sh reports a missing first image" status_is 1

fresh_data 2
touch "$work/data/image.cbf"
run_it bash "$EXAMPLES/oneRunImageOnly.sh" "$work/data/image.cbf"
check "oneRunImageOnly.sh rejects an image name without a run field" status_is 2

fresh_data 2
export FAIL_RUNS="1"
run_it bash "$EXAMPLES/oneRunImageOnly.sh" "$work/data/xtal_1_00001.cbf"
check "oneRunImageOnly.sh exits with status 1 when indexing fails" status_is 1

fresh_data 2
run_it bash "$EXAMPLES/oneRunSADCL.sh" xtal 1.80 198 "$CELL" "$work/data" 1
check "oneRunSADCL.sh keeps the Bijvoet pairs separate" log_has "^AUTOXDS xtal_1_00001.cbf .* -friedel false$"

fresh_data 2
run_it bash "$EXAMPLES/oneRunSAD2structureCL.sh" xtal 1.80 198 "$CELL" "$work/data" 1 Se 6
check "oneRunSAD2structureCL.sh exits with status 0" status_is 0
check "it runs autoxds with -friedel false" log_has "^AUTOXDS xtal_1_00001.cbf .* -friedel false$"
check "it loads the CCP4 module, which supplies SHELX" log_has "^MODULE load ccp4/9.0.005$"
check "it calls solve_structure_lite with the default number of tries" log_has "^SOLVE xtal_1_xds/xtal_1_truncate.mtz -anomatom Se -natom 6 -ntry 50$"

fresh_data 2
run_it bash "$EXAMPLES/oneRunSAD2structureCL.sh" xtal 1.80 198 "$CELL" "$work/data" 1 S 12 200
check "the optional ninth argument sets the number of tries" log_has "^SOLVE .* -anomatom S -natom 12 -ntry 200$"

fresh_data 2
# shellcheck disable=SC2086
run_it bash "$EXAMPLES/oneRunSAD2structureCL.sh" xtal 1.80 198 $CELL "$work/data" 1 Se 6
check "it accepts the cell split into six arguments" log_has "^SOLVE xtal_1_xds/xtal_1_truncate.mtz -anomatom Se -natom 6 -ntry 50$"

fresh_data 2
run_it bash "$EXAMPLES/oneRunSAD2structureCL.sh" xtal 1.80 198 "$CELL" "$work/data" 1 Se
check "it rejects a missing number of sites" status_is 2

fresh_data 2
run_it bash "$EXAMPLES/oneRunSAD2structureCL.sh" xtal 1.80 198 "$CELL" "$work/data" 1 Se six
check "it rejects a number of sites that is not an integer" status_is 2

fresh_data 2
run_it bash "$EXAMPLES/oneRunSAD2structureCL.sh" xtal 1.80 198 "$CELL" "$work/data" 1 34 6
check "it rejects a scatterer that is not an element symbol" status_is 2

fresh_data 2
export FAIL_RUNS="1"
run_it bash "$EXAMPLES/oneRunSAD2structureCL.sh" xtal 1.80 198 "$CELL" "$work/data" 1 Se 6
check "it skips the structure solution when autoxds fails" log_lacks "^SOLVE"

fresh_data 2
export SOLVE_FAILS=1
run_it bash "$EXAMPLES/oneRunSAD2structureCL.sh" xtal 1.80 198 "$CELL" "$work/data" 1 Se 6
check "it exits with status 1 when no sites are written" status_is 1

# ---------------------------------------------------------------------------
# oneRunDminFind.sh
# ---------------------------------------------------------------------------
echo
echo "oneRunDminFind.sh"

fresh_data 1
run_it bash "$DMINFIND" xtal 198 "$CELL" "$work/data" 1 2.00 1.50
check "rejects too few arguments" status_is 2

fresh_data 1
export SLURM_JOB_ID=1
run_it bash "$DMINFIND" xtal 198 "$CELL" "$work/data" 1 2.00 1.50 5
check "refuses to be submitted with sbatch" status_is 2
unset SLURM_JOB_ID

fresh_data 1
run_it bash "$DMINFIND" xtal 198 "$CELL" "$work/data" 1 2.00 abc 5
check "rejects a resolution limit that is not a number" status_is 2

fresh_data 1
run_it bash "$DMINFIND" xtal 198 "$CELL" "$work/data" 1 2.00 1.50 0
check "rejects an increment of zero" status_is 2

fresh_data 1
run_it bash "$DMINFIND" xtal 198 "$CELL" "$work/data" 3 2.00 1.50 5
check "reports a missing first image" status_is 1

fresh_data 1
run_it bash "$DMINFIND" xtal 198 "$CELL" "$work/data" 1 2.00 1.50 5
check "submission exits with status 0" status_is 0
check "a whole number is the number of increments" out_has "limits to test: 2.00 1.90 1.80 1.70 1.60 1.50$"
check "the array has one task per limit" log_has "mode=.*--array=1-6 "
check "two jobs are submitted" log_count_is "^SBATCH" 2
check "the summary job waits for the array" log_has "--dependency=afterany:4242 "

fresh_data 1
run_it bash "$DMINFIND" xtal 198 "$CELL" "$work/data" 1 2.00 1.50 0.10
check "a number with a decimal point is the size of the increment" out_has "limits to test: 2.00 1.90 1.80 1.70 1.60 1.50$"

fresh_data 1
run_it bash "$DMINFIND" xtal 198 "$CELL" "$work/data" 1 2.00 1.45 0.25
check "the end limit is tested when the increments do not reach it" out_has "limits to test: 2.00 1.75 1.50 1.45$"

fresh_data 1
run_it bash "$DMINFIND" xtal 198 "$CELL" "$work/data" 1 1.50 2.00 0.25
check "the search can run from high to low resolution" out_has "limits to test: 1.50 1.75 2.00$"

fresh_data 1
run_it bash "$DMINFIND" xtal 198 "$CELL" "$work/data" 1 2.0 1.5 4
check "a third decimal is used when two are not enough" out_has "limits to test: 2.000 1.875 1.750 1.625 1.500$"

fresh_data 1
export MAXPAR=2
run_it bash "$DMINFIND" xtal 198 "$CELL" "$work/data" 1 2.00 1.50 5
check "MAXPAR limits the tests that run at once" log_has "--array=1-6%2 "
unset MAXPAR

fresh_data 1
export FRIEDEL=maybe
run_it bash "$DMINFIND" xtal 198 "$CELL" "$work/data" 1 2.00 1.50 5
check "rejects a FRIEDEL value that is not true or false" status_is 2

# set_dmf: set the variables that oneRunDminFind.sh passes to its jobs.
set_dmf() {
  export DMF_STEM=xtal DMF_SYMM=198 DMF_CELL="$CELL" DMF_IMAGEDIR="$work/data"
  export DMF_RUN=1 DMF_LIMITS="2.00 1.90 1.80 1.70 1.60 1.50" DMF_FRIEDEL=true
  export DMF_LAST="" DMF_CC_MIN=0.30 DMF_OUTDIR=xtal_1_dminFind
}
dmf="$work/data/xtal_1_dminFind"

fresh_data 1
set_dmf
export DMF_MODE=array SLURM_ARRAY_TASK_ID=3
run_it bash "$DMINFIND"
check "an array task exits with status 0" status_is 0
check "task 3 tests the third limit" log_has "^AUTOXDS xtal_1_00001.cbf -highres 1.80 -symm 198 -cell 114.10 114.10 114.10 90.00 90.00 90.00 -friedel true$"
check "an array task loads the XDS module" log_has "^MODULE load XDS/20260616$"
check "an array task loads the Durin module" log_has "^MODULE load durin/2026.08-GCCcore-14.3.0$"
check "an array task loads the CCP4 module" log_has "^MODULE load ccp4/9.0.005$"
check "the output directory carries the limit" test -s "$dmf/xtal_1_1.80A_xds/xtal_1_xds.mtz"
check "the summary file carries the limit" test -s "$dmf/xtalaimlessRun1_1.80A_Summary.txt"
check "the summary file holds only the summary table" bash -c "! grep -q 'Lines before' '$dmf/xtalaimlessRun1_1.80A_Summary.txt'"
check "the working directory is removed" test ! -e "$dmf/work_1.80A"
check "the image directory gains no xtal_1_xds directory" test ! -e "$work/data/xtal_1_xds"

run_it bash "$DMINFIND"
check "a repeated test keeps the earlier result once as _old" test -d "$dmf/xtal_1_1.80A_xds_old"

fresh_data 1
set_dmf
export DMF_FRIEDEL=false DMF_LAST=900
export DMF_MODE=array SLURM_ARRAY_TASK_ID=1
run_it bash "$DMINFIND"
check "FRIEDEL and LAST reach autoxds" log_has "^AUTOXDS xtal_1_00001.cbf -highres 2.00 .* -friedel false -last 900$"

fresh_data 1
set_dmf
export FAIL_LIMITS="1.60"
for task in 1 2 3 4 5 6; do
  DMF_MODE=array SLURM_ARRAY_TASK_ID=$task bash "$DMINFIND" > /dev/null 2>&1
done
export DMF_MODE=summary
run_it bash "$DMINFIND"
check "the table is written" test -s "$dmf/dminFind_summary.txt"
check "the table reports CC(1/2) of the outer shell" out_has "^1.80 .* ok .* 0.400 "
check "the table reports the other outer-shell statistics" out_has "^2.00 *ok *0.901 *6.0 *0.600 *98.7 *6.5 "
check "the table reports the AIMLESS estimate of the limit" out_has "^2.00 .* 1.71A$"
check "a failed test is marked in the table" out_has "^1.60 *failed "
check "the suggested limit has a CC(1/2) of at least 0.30" out_has "Suggested limit: 1.70 A"
check "a search with a failed test exits with status 1" status_is 1

fresh_data 1
set_dmf
export DMF_CC_MIN=0.50
for task in 1 2 3 4 5 6; do
  DMF_MODE=array SLURM_ARRAY_TASK_ID=$task bash "$DMINFIND" > /dev/null 2>&1
done
export DMF_MODE=summary
run_it bash "$DMINFIND"
check "CC_MIN changes the suggested limit" out_has "Suggested limit: 1.90 A"
check "a search with no failed test exits with status 0" status_is 0

fresh_data 1
set_dmf
export DMF_LIMITS="2.00 1.90" DMF_CC_MIN=0.30
for task in 1 2; do
  DMF_MODE=array SLURM_ARRAY_TASK_ID=$task bash "$DMINFIND" > /dev/null 2>&1
done
export DMF_MODE=summary
run_it bash "$DMINFIND"
check "a limit at the end of the search prompts a wider search" out_has "true limit"

fresh_data 1
set_dmf
export DMF_LIMITS="1.60 1.50"
for task in 1 2; do
  DMF_MODE=array SLURM_ARRAY_TASK_ID=$task bash "$DMINFIND" > /dev/null 2>&1
done
export DMF_MODE=summary
run_it bash "$DMINFIND"
check "no suggestion is made when every outer shell is too weak" out_has "No test has a CC(1/2) of at least 0.30"

# ---------------------------------------------------------------------------
# The dmin-select skill
# ---------------------------------------------------------------------------
echo
echo "dmin-select skill"

# make_search: fill a dminFind folder with six tests from 2.00 to 1.50 A.
# In the stand-in data, CC(1/2) of the outer shell is 0.60, 0.50, 0.40, 0.30,
# 0.20, and 0.10, and I/sd(I) is 6.0, 5.0, 4.0, 3.0, 2.0, and 1.0.
make_search() {
  fresh_data 1
  set_dmf
  if [ -n "${1:-}" ]; then
    export FAIL_LIMITS="$1"
  fi
  local task
  for task in 1 2 3 4 5 6; do
    DMF_MODE=array SLURM_ARRAY_TASK_ID=$task bash "$DMINFIND" > /dev/null 2>&1
  done
  unset DMF_MODE SLURM_ARRAY_TASK_ID FAIL_LIMITS
  : > "$CALL_LOG"
}

run_it python3 -m py_compile "$SELECT"
check "dmin_select.py compiles" status_is 0
check "SKILL.md has a name and a description" bash -c "head -4 '$repo/skills/dmin-select/SKILL.md' | grep -q '^name: dmin-select' && head -4 '$repo/skills/dmin-select/SKILL.md' | grep -q '^description: '"

make_search
run_it python3 "$SELECT" "$dmf" --criteria "cc_half >= 0.30"
check "CC(1/2) >= 0.30 selects 1.70 A" out_has "^Result: 1.70 A"
check "a selection that meets the criteria exits with status 0" status_is 0
check "the report file is written" test -s "$dmf/dminSelect_report.txt"
check "the JSON file names the selected limit" bash -c "grep -q '\"selected_limit\": \"1.70\"' '$dmf/dminSelect_report.json'"
check "the criteria are printed as they were applied" out_has "1. CC(1/2) >= 0.3 in the outer shell"
check "the table marks the tests that fail" out_has "^1.60 .* fails CC(1/2)$"

make_search
run_it python3 "$SELECT" "$dmf" --criteria "i_over_sigma >= 2.0"
check "I/sigma >= 2.0 selects 1.60 A" out_has "^Result: 1.60 A"

make_search
run_it python3 "$SELECT" "$dmf" --criteria "I/sig = 1.5"
check "a bare threshold for I/sigma means at least" out_has "^Result: 1.60 A"

make_search
run_it python3 "$SELECT" "$dmf" --criteria "CC_{1/2} = 0.30"
check "the spelling CC_{1/2} is understood" out_has "^Result: 1.70 A"

make_search
run_it python3 "$SELECT" "$dmf" --criteria "cc_half >= 0.30, i_over_sigma >= 3.5"
check "two criteria must both be met" out_has "^Result: 1.80 A"

make_search
run_it python3 "$SELECT" "$dmf" --criteria "i/sigma >= 2 and completeness >= 99 (overall)"
check "a criterion can name the data overall" out_has "2. Compl(%) >= 99 in the data overall"
check "the word and separates two criteria" out_has "^Result: 1.60 A"

make_search
run_it python3 "$SELECT" "$dmf" --criteria "rmeas <= 0.5"
check "a criterion on an R factor uses at most" out_has "^Result: no test meets every criterion"

make_search
run_it python3 "$SELECT" "$dmf"
check "the default criterion is CC(1/2) >= 0.30" out_has "^Result: 1.70 A"

make_search
run_it python3 "$SELECT" "$dmf" --criteria "cc_half >= 0.05"
check "the highest resolution in the search is selected when it passes" out_has "^Result: 1.50 A"
check "the report warns that the true limit may lie beyond the search" out_has "true limit may lie beyond"

make_search
run_it python3 "$SELECT" "$dmf" --criteria "cc_half >= 0.90"
check "no limit is selected when no test passes" out_has "^Result: no test meets every criterion"
check "the closest test is named" out_has "^Closest: 2.00 A"
check "the report advises a search at lower resolution" out_has "Repeat the search at lower resolution"
check "a search with no passing test exits with status 1" status_is 1

make_search "1.70"
run_it python3 "$SELECT" "$dmf" --criteria "cc_half >= 0.30"
check "a failed test is never selected" out_has "^Result: 1.80 A"
check "a failed test is listed as failed" out_has "^1.70 .* failed "

# A folder that holds only the subfolders, without the summary files.
make_search
mkdir -p "$work/logs_only"
cp -r "$dmf"/xtal_1_*A_xds "$work/logs_only/"
run_it python3 "$SELECT" "$work/logs_only" --criteria "cc_half >= 0.30"
check "the AIMLESS logs in the subfolders are read when there are no summary files" out_has "^Result: 1.70 A"

make_search
cp -r "$dmf/xtal_1_1.50A_xds" "$dmf/xtal_1_1.40A_xds_old"
run_it python3 "$SELECT" "$dmf" --criteria "cc_half >= 0.05"
check "folders that end in _old are ignored" out_has "^Result: 1.50 A"

make_search
run_it python3 "$SELECT" "$dmf" --criteria "wilson_b > 3"
check "an unknown statistic without a model is a usage error" status_is 2

make_search
run_it python3 "$SELECT" "$dmf" --criteria "keep the signal strong"
check "plain English without a model is a usage error" status_is 2

make_search
run_it python3 "$SELECT" "$dmf" --criteria "cc_half >= 1.5"
check "a threshold outside the sensible range is a usage error" status_is 2

run_it python3 "$SELECT" "$work/nowhere" --criteria "cc_half >= 0.30"
check "a missing folder is a usage error" status_is 2

mkdir -p "$work/empty"
run_it python3 "$SELECT" "$work/empty" --criteria "cc_half >= 0.30"
check "a folder without tests is a usage error" status_is 2

# The tests below talk to the stand-in Ollama server.
start_server() {
  local port try
  port="$(python3 -c 'import socket
s = socket.socket()
s.bind(("127.0.0.1", 0))
print(s.getsockname()[1])
s.close()')"
  export OLLAMA_HOST="127.0.0.1:$port"
  ollama serve > /dev/null 2>&1 &
  server=$!
  for try in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    if ollama list > /dev/null 2>&1; then
      break
    fi
    sleep 0.25
  done
  : > "$CALL_LOG"
}
stop_server() {
  kill "$server" > /dev/null 2>&1
  wait "$server" 2> /dev/null
}

make_search
start_server
run_it python3 "$SELECT" "$dmf" --criteria "CC half of 0.3 with I over sigma of one and a half" --model llama3.1:8b --ollama-host "http://$OLLAMA_HOST"
stop_server
check "plain English is interpreted through the model" out_has "interpreted by the model llama3.1:8b"
check "the interpreted criteria are printed" out_has "2. I/sd(I) >= 1.5 in the outer shell"
check "the program makes the selection from the interpreted criteria" out_has "^Result: 1.70 A"
check "the skill is sent to the model" log_has "^OLLAMA generate model=llama3.1:8b json=True skill=True$"
check "a commentary is requested" log_has "^OLLAMA generate model=llama3.1:8b json=False skill=True$"
check "a commentary with known numbers is kept" out_has "^The limit of 1.70 A was selected by the program.$"
check "the commentary is labeled as the work of the model" out_has "the selection above was made by the program, not by the model"

make_search
export STUB_COMMENTARY="The limit of 1.37 A is better."
start_server
run_it python3 "$SELECT" "$dmf" --criteria "CC half of 0.3" --model llama3.1:8b --ollama-host "http://$OLLAMA_HOST"
stop_server
check "a commentary with an invented number is discarded" out_has "commentary of the model was discarded"
check "the invented number does not reach the report" bash -c "! grep -q 'is better' '$dmf/dminSelect_report.txt'"
check "the selection is unaffected by the commentary" out_has "^Result: 1.70 A"

make_search
start_server
run_it python3 "$SELECT" "$dmf" --criteria "CC half of 0.3" --model llama3.1:8b --ollama-host "http://$OLLAMA_HOST" --no-commentary
stop_server
check "the commentary can be switched off" log_count_is "^OLLAMA generate" 1

make_search
start_server
run_it python3 "$SELECT" "$dmf" --criteria "cc_half >= 0.30" --model llama3.1:8b --ollama-host "http://$OLLAMA_HOST"
stop_server
check "structured criteria are not sent to the model for interpretation" log_lacks "json=True"

make_search
export STUB_CRITERIA_JSON="this is not JSON"
start_server
run_it python3 "$SELECT" "$dmf" --criteria "CC half of 0.3" --model llama3.1:8b --ollama-host "http://$OLLAMA_HOST"
stop_server
check "a reply that is not JSON is a usage error" status_is 2
check "the model is asked twice before giving up" log_count_is "json=True" 2

make_search
export STUB_CRITERIA_JSON='{"criteria": [{"statistic": "b_factor", "operator": ">=", "value": 3}]}'
start_server
run_it python3 "$SELECT" "$dmf" --criteria "B factor above 3" --model llama3.1:8b --ollama-host "http://$OLLAMA_HOST"
stop_server
check "a statistic that the model invents is rejected" status_is 2

make_search
export STUB_CRITERIA_JSON='{"criteria": [{"statistic": "cc_half", "operator": ">=", "value": 30}]}'
start_server
run_it python3 "$SELECT" "$dmf" --criteria "CC half of 30 percent" --model llama3.1:8b --ollama-host "http://$OLLAMA_HOST"
stop_server
check "a threshold from the model outside the sensible range is rejected" status_is 2

make_search
run_it python3 "$SELECT" "$dmf" --criteria "CC half of 0.3" --model llama3.1:8b --ollama-host "http://127.0.0.1:9"
check "a server that does not answer is a usage error" status_is 2

# ---------------------------------------------------------------------------
# oneRunDminSelect.sh
# ---------------------------------------------------------------------------
echo
echo "oneRunDminSelect.sh"
export AUTOXDS_SLURM="$repo"

run_it bash -n "$DMINSELECT"
check "oneRunDminSelect.sh has valid syntax" status_is 0

make_search
run_it bash "$DMINSELECT" "$dmf" llama3.1:8b
check "rejects too few arguments" status_is 2

make_search
run_it bash "$DMINSELECT" "$work/nowhere" llama3.1:8b "cc_half >= 0.30"
check "reports a missing folder" status_is 1

make_search
run_it bash "$DMINSELECT" "$dmf" llama3.1:8b "CC half of 0.3 with I over sigma of one and a half"
check "the job exits with status 0" status_is 0
check "the Ollama module is loaded" log_has "^MODULE load ollama$"
check "a private server is started" log_has "^OLLAMA serve$"
check "the requested model is used" log_has "^OLLAMA generate model=llama3.1:8b "
check "the selection is reported" out_has "^Result: 1.70 A"
check "the report is written in the folder" test -s "$dmf/dminSelect_report.txt"
server_pid="$(echo "$out" | sed -n 's/.*(process \([0-9]*\)).*/\1/p')"
check "the job reports the process number of the server" test -n "$server_pid"
check "the server is stopped when the job ends" bash -c "! kill -0 ${server_pid:-1} 2> /dev/null"

make_search
run_it bash "$DMINSELECT" "$dmf" llama3.1:8b i_over_sigma '>=' 2.0
check "criteria that arrive as separate words are joined" out_has "^Result: 1.60 A"

make_search
export OLLAMA_MODULE=ollama/0.9.9
run_it bash "$DMINSELECT" "$dmf" llama3.1:8b "cc_half >= 0.30"
check "OLLAMA_MODULE selects another version" log_has "^MODULE load ollama/0.9.9$"

make_search
export OLLAMA_MODULE=ollama/missing
run_it bash "$DMINSELECT" "$dmf" llama3.1:8b "cc_half >= 0.30"
check "a module that fails to load stops the job" status_is 1
check "no server is started after a failed module load" log_lacks "^OLLAMA serve"

make_search
run_it bash "$DMINSELECT" "$dmf" mistral:7b "cc_half >= 0.30"
check "a model that is not installed stops the job" status_is 1
check "the installed models are listed" out_has "llama3.1:8b"
check "a missing model is not downloaded by default" log_lacks "^OLLAMA pull"

make_search
export PULL=yes
run_it bash "$DMINSELECT" "$dmf" mistral:7b "cc_half >= 0.30"
check "PULL=yes tries to download a missing model" log_has "^OLLAMA pull mistral:7b$"
check "a failed download stops the job" status_is 1

make_search
export COMMENTARY=no
run_it bash "$DMINSELECT" "$dmf" llama3.1:8b "CC half of 0.3"
check "COMMENTARY=no skips the commentary" log_count_is "^OLLAMA generate" 1

make_search
run_it bash "$DMINSELECT" "$dmf" llama3.1:8b "cc_half >= 0.90"
check "the job exits with status 1 when no test meets the criteria" status_is 1

unset AUTOXDS_SLURM

# ---------------------------------------------------------------------------
# The sbatch stand-in for a computer without SLURM
# ---------------------------------------------------------------------------
echo
echo "mac/sbatch"

LOCAL_SBATCH="$repo/mac/sbatch"
export LOCAL_SBATCH_STATE="$work/sbatch_state"
mkdir -p "$work/jobs"

# A small job that reports what it was given.
cat > "$work/jobs/report.sh" <<'JOB'
#!/usr/bin/env bash
#SBATCH --job-name=report
#SBATCH --output=report_%j.out
#SBATCH --cpus-per-task=2
echo "task=${SLURM_ARRAY_TASK_ID:-none} count=$# first=${1:-} foo=${FOO:-} job=${SLURM_JOB_ID:-}"
if [ "${1:-}" == "fail" ]; then
  exit 3
fi
JOB

# A job that records when it starts and ends, to show what runs at once.
cat > "$work/jobs/timed.sh" <<'JOB'
#!/usr/bin/env bash
echo "start $SLURM_ARRAY_TASK_ID" >> "$TIMED_LOG"
sleep 1
echo "end $SLURM_ARRAY_TASK_ID" >> "$TIMED_LOG"
JOB

# in_jobs COMMAND...: run a command in the job directory.
in_jobs() {
  (cd "$work/jobs" && "$@")
}

run_it bash -n "$LOCAL_SBATCH"
check "the stand-in has valid syntax" status_is 0

run_it in_jobs bash "$LOCAL_SBATCH"
check "it rejects a call without a script" status_is 1

run_it in_jobs bash "$LOCAL_SBATCH" nowhere.sh
check "it reports a script that does not exist" status_is 1

fresh_data 1
job="$(in_jobs bash "$LOCAL_SBATCH" --parsable report.sh 'a b' c 2> /dev/null)"
check "--parsable prints only the job number" bash -c "echo '$job' | grep -q '^[0-9][0-9]*$'"
check "the #SBATCH line names the output file" test -s "$work/jobs/report_${job}.out"
check "a quoted argument stays one argument" grep -q "count=2 first=a b " "$work/jobs/report_${job}.out"
check "the job sees its job number" grep -q "job=${job}$" "$work/jobs/report_${job}.out"

fresh_data 1
run_it in_jobs bash "$LOCAL_SBATCH" report.sh
check "without --parsable it answers like sbatch" out_has "^Submitted batch job [0-9][0-9]*$"

fresh_data 1
job="$(in_jobs bash "$LOCAL_SBATCH" --parsable --output=named_%j.out report.sh 2> /dev/null)"
check "an option on the command line wins over the #SBATCH line" test -s "$work/jobs/named_${job}.out"

fresh_data 1
job="$(in_jobs bash "$LOCAL_SBATCH" --parsable --export=ALL,FOO=bar report.sh 2> /dev/null)"
check "--export passes a variable to the job" grep -q "foo=bar " "$work/jobs/report_${job}.out"

fresh_data 1
job="$(in_jobs bash "$LOCAL_SBATCH" --parsable --array=1-3 --output=array_%A_%a.out report.sh 2> /dev/null)"
check "an array writes one output file per task" test -s "$work/jobs/array_${job}_3.out"
check "each task sees its task number" grep -q "task=2 " "$work/jobs/array_${job}_2.out"

fresh_data 1
job="$(in_jobs bash "$LOCAL_SBATCH" --parsable --array=2,5 --output=list_%A_%a.out report.sh 2> /dev/null)"
check "an array can be a list of numbers" test -s "$work/jobs/list_${job}_5.out"
check "a number that is not in the list is not run" test ! -e "$work/jobs/list_${job}_3.out"

fresh_data 1
export LOCAL_SBATCH_CORES=8
run_it in_jobs bash "$LOCAL_SBATCH" --array=1-4 --output=c_%A_%a.out report.sh
check "the tasks at once are the cores divided by the cores per task" out_has "tasks 1 2 3 4, 4 at a time"
run_it in_jobs bash "$LOCAL_SBATCH" --array=1-4%2 --output=c_%A_%a.out report.sh
check "a limit after the percent sign lowers the tasks at once" out_has ", 2 at a time"
run_it in_jobs bash "$LOCAL_SBATCH" --array=1-4 --cpus-per-task=20 --output=c_%A_%a.out report.sh
check "a task that asks for more cores than exist runs alone" out_has ", 1 at a time"
export LOCAL_SBATCH_MAXPAR=3
run_it in_jobs bash "$LOCAL_SBATCH" --array=1-4 --output=c_%A_%a.out report.sh
check "LOCAL_SBATCH_MAXPAR lowers the tasks at once" out_has ", 3 at a time"
unset LOCAL_SBATCH_MAXPAR

export TIMED_LOG="$work/jobs/timed_serial.log"
run_it in_jobs bash "$LOCAL_SBATCH" --array=1-2 --cpus-per-task=8 --output=t_%A_%a.out timed.sh
check "tasks that run one at a time do not overlap" bash -c "[ \"\$(tr '\n' ' ' < '$TIMED_LOG')\" == 'start 1 end 1 start 2 end 2 ' ]"
export TIMED_LOG="$work/jobs/timed_parallel.log"
run_it in_jobs bash "$LOCAL_SBATCH" --array=1-2 --cpus-per-task=1 --output=t_%A_%a.out timed.sh
check "tasks that run at once overlap" bash -c "[ \"\$(head -n 2 '$TIMED_LOG' | cut -d' ' -f1 | tr '\n' ' ')\" == 'start start ' ]"
unset LOCAL_SBATCH_CORES TIMED_LOG

fresh_data 1
run_it in_jobs bash "$LOCAL_SBATCH" report.sh fail
check "a failed job still counts as submitted" status_is 0
run_it in_jobs bash "$LOCAL_SBATCH" --wait report.sh fail
check "--wait returns the exit status of the job" status_is 3

mkdir -p "$work/slurmbin"
printf '#!/usr/bin/env bash\nexit 0\n' > "$work/slurmbin/scontrol"
chmod +x "$work/slurmbin/scontrol"
run_it in_jobs env PATH="$work/slurmbin:$PATH" bash "$LOCAL_SBATCH" report.sh
check "it refuses to run where a real SLURM is installed" status_is 1
run_it in_jobs env PATH="$work/slurmbin:$PATH" LOCAL_SBATCH_FORCE=1 bash "$LOCAL_SBATCH" report.sh
check "LOCAL_SBATCH_FORCE=1 overrides the refusal" status_is 0

# The scripts of the repository, run through the stand-in from start to end.
# The stand-in is called through a small wrapper, so that these tests do not
# depend on the file mac/sbatch being marked as executable.
mkdir -p "$work/shimbin"
printf '#!/usr/bin/env bash\nexec bash "%s" "$@"\n' "$LOCAL_SBATCH" > "$work/shimbin/sbatch"
chmod +x "$work/shimbin/sbatch"
fresh_data 3
run_it in_jobs env PATH="$work/shimbin:$PATH" MERGE_EVERY=1 MERGE_CPUS=1 bash "$PARALLEL" xtal 1.50 198 "$CELL" "$work/data" 3
check "parallelNruns.sh runs to the end through the stand-in" status_is 0
check "every run is processed" log_count_is "^AUTOXDS" 3
check "the merge of runs 1 to 2 is made" log_has "-mergedir runs1to2 -friedel true -data xtal_1_xds -data xtal_2_xds$"
check "the final merge is made after the runs" log_has "-mergedir runs1to3 -friedel true -data xtal_1_xds -data xtal_2_xds -data xtal_3_xds$"
check "the merged file exists" test -s "$work/data/runs1to3/merge_aimless.mtz"
check "the log files of the runs are written" bash -c "ls '$work/jobs'/parallelNruns_xtal_*_3.out > /dev/null 2>&1"

fresh_data 1
run_it in_jobs env PATH="$work/shimbin:$PATH" bash "$DMINFIND" xtal 198 "$CELL" "$work/data" 1 2.00 1.50 5
check "oneRunDminFind.sh runs to the end through the stand-in" status_is 0
check "every limit is tested" log_count_is "^AUTOXDS" 6
check "the summary job writes the table after the tests" grep -q "Suggested limit: 1.70 A" "$work/data/xtal_1_dminFind/dminFind_summary.txt"

fresh_data 2
run_it in_jobs env PATH="$work/shimbin:$PATH" bash "$LOCAL_SBATCH" --parsable "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 2
check "cumulativeNruns.sh runs through the stand-in" log_has "-mergedir one2 -friedel true -data xtal_1_xds -data xtal_2_xds$"
check "its log file is named by its #SBATCH line" bash -c "ls '$work/jobs'/cumulativeNruns_*.out > /dev/null 2>&1"

# ---------------------------------------------------------------------------
# Defaults on a Mac
# ---------------------------------------------------------------------------
echo
echo "defaults on a Mac"

# A stand-in for uname that reports a Mac, and a home directory that holds
# autoxds4mac. The variables AUTOXDS, MULTISCALE, and SOLVE are removed for
# these tests, so that the scripts must find the helpers by themselves.
mkdir -p "$work/macbin" "$work/machome/software/autoxds4mac/autoxdsfiles"
cat > "$work/macbin/uname" <<'STUB'
#!/usr/bin/env bash
case "${1:-}" in
  -s) echo Darwin ;;
  -m) echo arm64 ;;
  *) echo Darwin ;;
esac
STUB
chmod +x "$work/macbin/uname"
cp "$work/bin/autoxds.sh" "$work/machome/software/autoxds4mac/autoxds.sh"
cp "$work/bin/multiscale.sh" "$work/machome/software/autoxds4mac/multiscale.sh"
cp "$work/bin/solve_structure_lite" "$work/machome/software/autoxds4mac/autoxdsfiles/solve_structure_lite"

# on_mac COMMAND...: run a command as if on a Mac with a fresh environment.
on_mac() {
  env -u AUTOXDS -u MULTISCALE -u SOLVE HOME="$work/machome" \
    PATH="$work/macbin:$PATH" "$@"
}

fresh_data 2
run_it on_mac bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 2
check "cumulativeNruns.sh finds autoxds4mac on a Mac" log_count_is "^AUTOXDS" 2
check "it finds multiscale.sh of autoxds4mac" log_has "^MULTISCALE "
check "no module is loaded on a Mac" log_lacks "^MODULE"
check "it exits with status 0" status_is 0

fresh_data 2
run_it on_mac env XDS_MODULE=XDS/20260616 bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 2
check "a module that is named explicitly is still loaded on a Mac" log_has "^MODULE load XDS/20260616$"

fresh_data 1
run_it on_mac bash "$EXAMPLES/oneRunCL.sh" xtal 1.80 198 "$CELL" "$work/data" 1
check "oneRunCL.sh finds autoxds4mac on a Mac" log_has "^AUTOXDS xtal_1_00001.cbf -highres 1.80 "

fresh_data 1
run_it on_mac bash "$EXAMPLES/oneRunSAD2structureCL.sh" xtal 1.80 198 "$CELL" "$work/data" 1 Se 6
check "the structure example finds solve_structure_lite of autoxds4mac" log_has "^SOLVE xtal_1_xds/xtal_1_truncate.mtz "

fresh_data 3
set_pnr 3
export PNR_MODE=array SLURM_ARRAY_TASK_ID=1
run_it on_mac bash "$PARALLEL"
check "parallelNruns.sh finds autoxds4mac on a Mac" log_has "^AUTOXDS xtal_1_00001.cbf "

fresh_data 1
set_dmf
export DMF_MODE=array SLURM_ARRAY_TASK_ID=1
run_it on_mac bash "$DMINFIND"
check "oneRunDminFind.sh finds autoxds4mac on a Mac" log_has "^AUTOXDS xtal_1_00001.cbf -highres 2.00 "

# An older clone under the name autoxds is used when autoxds4mac is absent.
mkdir -p "$work/machome2/software/autoxds"
cp "$work/bin/autoxds.sh" "$work/machome2/software/autoxds/autoxds.sh"
fresh_data 1
run_it env -u AUTOXDS -u MULTISCALE -u SOLVE HOME="$work/machome2" PATH="$work/macbin:$PATH" bash "$EXAMPLES/oneRunCL.sh" xtal 1.80 198 "$CELL" "$work/data" 1
check "the folder ~/software/autoxds is used when autoxds4mac is absent" log_has "^AUTOXDS xtal_1_00001.cbf "

# On a computer that is not a Mac, the helpers are expected in
# ~/software/autoxds4sooner.
mkdir -p "$work/soonerhome/software/autoxds4sooner/autoxdsfiles"
cp "$work/bin/autoxds.sh" "$work/soonerhome/software/autoxds4sooner/autoxds.sh"
cp "$work/bin/multiscale.sh" "$work/soonerhome/software/autoxds4sooner/multiscale.sh"
cp "$work/bin/solve_structure_lite" "$work/soonerhome/software/autoxds4sooner/autoxdsfiles/solve_structure_lite"
on_sooner() {
  env -u AUTOXDS -u MULTISCALE -u SOLVE HOME="$work/soonerhome" "$@"
}

fresh_data 2
run_it on_sooner bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 2
check "cumulativeNruns.sh finds autoxds4sooner by default" log_count_is "^AUTOXDS" 2
check "it finds multiscale.sh of autoxds4sooner" log_has "^MULTISCALE "

fresh_data 1
run_it on_sooner bash "$EXAMPLES/oneRunSAD2structureCL.sh" xtal 1.80 198 "$CELL" "$work/data" 1 Se 6
check "the structure example finds the helpers of autoxds4sooner" log_has "^SOLVE xtal_1_xds/xtal_1_truncate.mtz "

fresh_data 3
set_pnr 3
for task in 1 2 3; do
  PNR_MODE=array SLURM_ARRAY_TASK_ID=$task on_sooner bash "$PARALLEL" > /dev/null 2>&1
done
export PNR_MODE=merge
run_it on_sooner bash "$PARALLEL"
check "parallelNruns.sh finds the helpers of autoxds4sooner" log_has "^MULTISCALE .*-mergedir runs1to3 "

fresh_data 1
set_dmf
export DMF_MODE=array SLURM_ARRAY_TASK_ID=1
run_it on_sooner bash "$DMINFIND"
check "oneRunDminFind.sh finds autoxds.sh of autoxds4sooner" log_has "^AUTOXDS xtal_1_00001.cbf -highres 2.00 "

# AUTOXDS_HOME names the folder of the helpers on any computer.
mkdir -p "$work/shared/autoxdsfiles"
cp "$work/bin/autoxds.sh" "$work/shared/autoxds.sh"
cp "$work/bin/multiscale.sh" "$work/shared/multiscale.sh"
fresh_data 2
run_it env -u AUTOXDS -u MULTISCALE -u SOLVE AUTOXDS_HOME="$work/shared" bash "$CUMULATIVE" xtal 1.50 198 "$CELL" "$work/data" 2
check "AUTOXDS_HOME names the folder of the helper scripts" log_count_is "^AUTOXDS" 2
check "the modules are still loaded when the computer is not a Mac" log_has "^MODULE load ccp4/9.0.005$"

make_search
run_it on_mac bash "$DMINSELECT" "$dmf" llama3.1:8b "cc_half >= 0.30"
check "oneRunDminSelect.sh loads no Ollama module on a Mac" log_lacks "^MODULE"
check "it finds the skill beside the script when it is run directly" out_has "^Result: 1.70 A"

# ---------------------------------------------------------------------------
echo
echo "$pass passed, $fail failed"
if [ "$fail" -gt 0 ]; then
  exit 1
fi
