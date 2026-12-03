#!/usr/bin/env bash
#
# Tests for cumulativeNruns.sh and parallelNruns.sh.
#
# The tests need neither SLURM, XDS, nor CCP4. Small stand-in programs
# replace sbatch, autoxds, multiscale, and mtzdmp, so the tests check the
# logic of the two scripts: the argument checks, the calls that they make,
# the screening of the runs, and the exit codes.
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
CELL='114.10 114.10 114.10 90.00 90.00 90.00'

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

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
mkdir -p "${root}_xds"
for r in ${FAIL_RUNS:-}; do
  if [ "$r" == "$run" ]; then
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

cat > "$work/bin/sbatch" <<'STUB'
#!/usr/bin/env bash
echo "SBATCH mode=${PNR_MODE:-} friedel=${PNR_FRIEDEL:-} cell=${PNR_CELL:-} $*" >> "$CALL_LOG"
echo "4242;sooner"
STUB

chmod +x "$work/bin/"*

export PATH="$work/bin:$PATH"
export AUTOXDS="$work/bin/autoxds.sh"
export MULTISCALE="$work/bin/multiscale.sh"
export CALL_LOG="$work/calls.log"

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
  unset MERGE_EVERY MERGE_MAXPAR MERGEDIR MERGE_TIME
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
echo
echo "$pass passed, $fail failed"
if [ "$fail" -gt 0 ]; then
  exit 1
fi
