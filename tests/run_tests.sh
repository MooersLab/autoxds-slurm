#!/usr/bin/env bash
#
# Tests for cumulativeNruns.sh, parallelNruns.sh, oneRunDminFind.sh, and the
# single-run scripts in examples.
#
# The tests need neither SLURM, XDS, nor CCP4. Small stand-in programs
# replace sbatch, module, autoxds, multiscale, mtzdmp, solve_structure_lite,
# and the SHELX programs, so the tests check the logic of the scripts: the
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
EXAMPLES="$repo/examples"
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
Mean((I)/sd(I))                             15.2      45.1       2.1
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

cat > "$work/bin/sbatch" <<'STUB'
#!/usr/bin/env bash
echo "SBATCH mode=${PNR_MODE:-} friedel=${PNR_FRIEDEL:-} cell=${PNR_CELL:-} $*" >> "$CALL_LOG"
echo "4242;sooner"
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
    XDS/missing|durin/missing|ccp4/missing) return 1 ;;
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
  unset FAIL_LIMITS SOLVE_FAILS DMF_MODE CC_MIN OUTDIR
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

for script in oneRun oneRunSAD oneRunSAD2structure oneRunCL oneRunSADCL oneRunSAD2structureCL; do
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
check "the table reports the other outer-shell statistics" out_has "^2.00 *ok *0.901 *2.1 *0.600 *98.7 *6.5 "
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
echo
echo "$pass passed, $fail failed"
if [ "$fail" -gt 0 ]; then
  exit 1
fi
