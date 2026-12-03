#!/usr/bin/env bash
#
# oneRunDminFind.sh
#
# Find the high-resolution limit of one run. The script processes the run
# several times with autoxds, each time with a different high-resolution
# limit, as a SLURM job array. When every test has finished, it gathers the
# statistics of the outer shell into one table.
#
# Run this script directly on a login node. Do not submit it with sbatch.
# The script submits two jobs itself:
#   1. a job array with one autoxds task per resolution limit, and
#   2. a summary job that SLURM holds until the whole array is done.
#
# Usage:
#   ./oneRunDminFind.sh stem symm cell imagedir run dmin_start dmin_end increments
#
#   increments  A whole number is the number of increments between the two
#               limits, so 5 gives 6 tests. A number with a decimal point is
#               the size of each increment in Angstroms, so 0.10 steps by
#               0.10 A. The end limit is always tested.
#
# Examples (both test 2.00, 1.90, 1.80, 1.70, 1.60, and 1.50 A):
#   ./oneRunDminFind.sh xtal 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1 2.00 1.50 5
#   ./oneRunDminFind.sh xtal 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1 2.00 1.50 0.10
#
# Output, in <imagedir>/<stem>_<run>_dminFind:
#   <stem>_<run>_<limit>A_xds                    autoxds output for each test
#   <stem>aimlessRun<run>_<limit>A_Summary.txt   AIMLESS summary table for each test
#   dminFind_summary.txt                         one line per test
# The names match those written by summary-rename-dir from
# https://github.com/MooersLab/aimless-summary-table-extraction
#
# Optional settings, given as environment variables before the command:
#   PARTITION  partition for the autoxds tasks      (default 32gb_20core)
#   CPUS       cores per autoxds task               (default 20)
#   MEM        memory per autoxds task              (default 28G)
#   TIME       time limit per autoxds task          (default 04:00:00)
#   MAXPAR     most tasks to run at once, 0 = all   (default 0)
#   FRIEDEL    true merges the Bijvoet pairs, false keeps
#              them separate for anomalous data     (default true)
#   LAST       last image to process                (default all images)
#   CC_MIN     lowest acceptable CC(1/2) in the outer shell, used for the
#              suggested limit                      (default 0.30)
#   OUTDIR     name of the output directory         (default <stem>_<run>_dminFind)
#   XDS_MODULE module that supplies XDS             (default XDS/20260616)
#   DURIN_MODULE module that supplies Durin         (default durin/2026.08-GCCcore-14.3.0)
#   CCP4_MODULE module that supplies CCP4           (default ccp4/9.0.005)
#   AUTOXDS_HOME directory of autoxds.sh
#              (~/software/autoxds4sooner, or autoxds4mac on a Mac)

set -uo pipefail

ME=oneRunDminFind.sh

usage() {
  echo "Usage: $ME stem symm cell imagedir run dmin_start dmin_end increments"
  echo "Example: $ME xtal 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1 2.00 1.50 5"
  echo "increments: a whole number is the number of increments, and a number"
  echo "with a decimal point is the size of each increment in Angstroms."
}

# ---------------------------------------------------------------------------
# Software environment
#
# On Sooner, XDS, Durin, and CCP4 are installed in a common area and are
# loaded as modules. Durin is the plugin that XDS depends upon to read HDF5
# images. CCP4 supplies POINTLESS, AIMLESS, TRUNCATE, MTZDMP, and the SHELX
# programs. Set XDS_MODULE, DURIN_MODULE, or CCP4_MODULE to load another
# version, or set any of them to an empty string to skip that module and
# take the programs from your PATH. Set CCP4_BIN to add a directory of CCP4
# programs to the PATH.
#
# On a Mac, no modules are loaded, CCP4 is taken from /Applications, and the
# helper scripts are taken from autoxds4mac. See docs/macos.md.
#
# AUTOXDS_HOME is the directory that holds autoxds.sh, multiscale.sh, and
# the autoxdsfiles folder.
# ---------------------------------------------------------------------------
if [ "$(uname -s)" == "Darwin" ]; then
  XDS_MODULE="${XDS_MODULE-}"
  DURIN_MODULE="${DURIN_MODULE-}"
  CCP4_MODULE="${CCP4_MODULE-}"
  if [ -z "${CCP4_BIN:-}" ] && [ -d /Applications/ccp4-9.0/ccp4-9/bin ]; then
    CCP4_BIN=/Applications/ccp4-9.0/ccp4-9/bin
  fi
  if [ -z "${AUTOXDS_HOME:-}" ]; then
    AUTOXDS_HOME="$HOME/software/autoxds4mac"
    for candidate in "$HOME/software/autoxds4mac" "$HOME/software/autoxds"; do
      if [ -f "$candidate/autoxds.sh" ]; then
        AUTOXDS_HOME="$candidate"
        break
      fi
    done
  fi
else
  XDS_MODULE="${XDS_MODULE-XDS/20260616}"
  DURIN_MODULE="${DURIN_MODULE-durin/2026.08-GCCcore-14.3.0}"
  CCP4_MODULE="${CCP4_MODULE-ccp4/9.0.005}"
  AUTOXDS_HOME="${AUTOXDS_HOME:-$HOME/software/autoxds4sooner}"
fi
CCP4_BIN="${CCP4_BIN:-}"

load_software() {
  local f name nounset=0
  case "$-" in
    *u*) nounset=1 ;;
  esac
  # The module system reads variables that may be unset.
  set +u
  if [ -n "$XDS_MODULE" ] || [ -n "$DURIN_MODULE" ] || [ -n "$CCP4_MODULE" ]; then
    # A batch job does not always inherit the module command, so look for it.
    if ! command -v module > /dev/null 2>&1; then
      for f in /etc/profile.d/lmod.sh /etc/profile.d/modules.sh /usr/share/lmod/lmod/init/bash; do
        if [ -r "$f" ]; then
          # shellcheck disable=SC1090
          source "$f"
          break
        fi
      done
    fi
    for name in "$XDS_MODULE" "$DURIN_MODULE" "$CCP4_MODULE"; do
      [ -n "$name" ] || continue
      if command -v module > /dev/null 2>&1; then
        if ! module load "$name"; then
          echo "ERROR: module load $name failed. List the versions with: module avail ${name%%/*}" 1>&2
          exit 1
        fi
        echo "Loaded module $name"
      else
        echo "WARNING: the module command was not found, so $name was not loaded. Its programs must be on your PATH." 1>&2
      fi
    done
  fi
  if [ "$nounset" -eq 1 ]; then
    set -u
  fi
  if [ -n "$CCP4_BIN" ]; then
    export CCP4_BIN
    export PATH="$CCP4_BIN:$PATH"
  fi
}

# is_number VALUE: true for a positive decimal number such as 2, 1.50, or .5
is_number() {
  case "$1" in
    ''|*[!0-9.]*|*.*.*|.) return 1 ;;
  esac
  awk -v v="$1" 'BEGIN { exit !(v + 0 > 0) }'
}

# decimals VALUE: number of digits after the decimal point
decimals() {
  local frac
  case "$1" in
    *.*)
      frac="${1#*.}"
      echo "${#frac}"
      ;;
    *) echo 0 ;;
  esac
}

# summary_value FILE PATTERN COLUMN: read one number from an AIMLESS summary
# table. COLUMN is overall or outer. Prints NA when the line is missing.
summary_value() {
  local value
  value="$(awk -v re="$2" -v col="$3" '
    $0 ~ re {
      if (col == "outer") print $NF
      else print $(NF - 2)
      exit
    }' "$1" 2> /dev/null)"
  echo "${value:-NA}"
}

# The script calls itself through sbatch. DMF_MODE tells each copy what to do.
# The settings travel to the jobs as DMF_ environment variables, not as
# arguments, because the Sooner job launcher splits quoted arguments.
mode="${DMF_MODE:-submit}"

case "$mode" in

  # ------------------------------------------------------------------
  # Submit mode: runs on the login node and submits the two jobs.
  # ------------------------------------------------------------------
  submit)
    if [ -n "${SLURM_JOB_ID:-}" ]; then
      echo "$ME: run this script directly (./$ME ...), not with sbatch" 1>&2
      exit 2
    fi
    if [ $# -ne 8 ]; then
      echo "$ME: expected 8 arguments, got $#" 1>&2
      usage
      exit 2
    fi

    stem="$1"
    symm="$2"
    cell="$3"
    imagedir="$4"
    run="$5"
    dstart="$6"
    dend="$7"
    incr="$8"

    case "$run" in
      ''|*[!0-9]*|0)
        echo "$ME: the run number must be a positive integer, got '$run'" 1>&2
        usage
        exit 2
        ;;
    esac
    for value in "$dstart" "$dend" "$incr"; do
      if ! is_number "$value"; then
        echo "$ME: the resolution limits and the increment must be positive numbers, got '$value'" 1>&2
        usage
        exit 2
      fi
    done
    case "${FRIEDEL:-true}" in
      [Tt][Rr][Uu][Ee]) friedel=true ;;
      [Ff][Aa][Ll][Ss][Ee]) friedel=false ;;
      *)
        echo "$ME: FRIEDEL must be true or false, got '${FRIEDEL}'" 1>&2
        exit 2
        ;;
    esac
    cc_min="${CC_MIN:-0.30}"
    if ! is_number "$cc_min"; then
      echo "$ME: CC_MIN must be a positive number, got '$cc_min'" 1>&2
      exit 2
    fi
    if [ ! -d "$imagedir" ]; then
      echo "$ME: image directory $imagedir not found" 1>&2
      exit 1
    fi
    imagedir="$(cd "$imagedir" && pwd)"
    if [ ! -f "$imagedir/${stem}_${run}_00001.cbf" ]; then
      echo "$ME: first image ${stem}_${run}_00001.cbf not found in $imagedir" 1>&2
      exit 1
    fi

    # A whole number is a count of increments. A number with a decimal
    # point is the size of each increment in Angstroms.
    case "$incr" in
      *.*) incr_kind=size ;;
      *) incr_kind=count ;;
    esac

    # Digits after the decimal point in the directory names: at least 2.
    dec=2
    for value in "$dstart" "$dend"; do
      if [ "$(decimals "$value")" -gt "$dec" ]; then
        dec="$(decimals "$value")"
      fi
    done
    if [ "$incr_kind" == "size" ] && [ "$(decimals "$incr")" -gt "$dec" ]; then
      dec="$(decimals "$incr")"
    fi

    # Build the list of limits from the start to the end. The end is always
    # included, and repeated values are dropped.
    limits="$(awk -v s="$dstart" -v e="$dend" -v inc="$incr" -v kind="$incr_kind" -v dec="$dec" '
      function fmt(v, d) { return sprintf("%." d "f", v) }
      BEGIN {
        n = 0
        if (kind == "count") {
          for (i = 0; i <= inc; i++) vals[n++] = s + i * (e - s) / inc
          # Use a third decimal when two cannot tell the values apart.
          for (i = 0; i < n; i++) {
            r = fmt(vals[i], dec) + 0
            if (r - vals[i] > 1e-6 || vals[i] - r > 1e-6) { if (dec < 3) dec = 3 }
          }
        } else {
          dir = (e < s) ? -1 : 1
          span = (e - s) * dir
          for (i = 0; i * inc <= span + 1e-9; i++) vals[n++] = s + dir * i * inc
          last = vals[n - 1]
          if (last - e > 1e-6 || e - last > 1e-6) vals[n++] = e
        }
        out = ""
        prev = ""
        for (i = 0; i < n; i++) {
          f = fmt(vals[i], dec)
          if (f != prev) out = out (out == "" ? "" : " ") f
          prev = f
        }
        print out
      }')"

    ntests="$(echo "$limits" | wc -w | tr -d ' ')"
    if [ "$ntests" -lt 1 ]; then
      echo "$ME: no resolution limits could be made from $dstart, $dend, and $incr" 1>&2
      exit 2
    fi
    if [ "$ntests" -gt 200 ]; then
      echo "$ME: $ntests tests is more than the limit of 200. Use a larger increment." 1>&2
      exit 2
    fi

    partition="${PARTITION:-32gb_20core}"
    cpus="${CPUS:-20}"
    mem="${MEM:-28G}"
    timelimit="${TIME:-04:00:00}"
    maxpar="${MAXPAR:-0}"

    array_spec="1-${ntests}"
    if [ "$maxpar" != "0" ]; then
      array_spec="${array_spec}%${maxpar}"
    fi

    self="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"

    export DMF_STEM="$stem"
    export DMF_SYMM="$symm"
    export DMF_CELL="$cell"
    export DMF_IMAGEDIR="$imagedir"
    export DMF_RUN="$run"
    export DMF_LIMITS="$limits"
    export DMF_FRIEDEL="$friedel"
    export DMF_LAST="${LAST:-}"
    export DMF_CC_MIN="$cc_min"
    export DMF_OUTDIR="${OUTDIR:-${stem}_${run}_dminFind}"

    # Job 1: the array, one autoxds task per resolution limit.
    export DMF_MODE=array
    array_id=$(sbatch --parsable --export=ALL \
      --job-name="dmin_${stem}_${run}" \
      --partition="$partition" --nodes=1 --ntasks=1 \
      --cpus-per-task="$cpus" --mem="$mem" --time="$timelimit" \
      --array="$array_spec" \
      --output="oneRunDminFind_${stem}_${run}_%A_%a.out" \
      --error="oneRunDminFind_${stem}_${run}_%A_%a.err" \
      "$self") || { echo "$ME: submission of the job array failed" 1>&2; exit 1; }
    array_id="${array_id%%;*}"
    echo "Submitted autoxds job array $array_id (tasks $array_spec) to $partition"
    echo "High-resolution limits to test: $limits"

    # Job 2: the summary. afterany makes SLURM hold it until every array
    # task has ended, so the table is still written if a test fails.
    export DMF_MODE=summary
    summary_id=$(sbatch --parsable --export=ALL \
      --job-name="dmin_${stem}_${run}_summary" \
      --partition="$partition" --nodes=1 --ntasks=1 \
      --cpus-per-task=1 --mem=1G --time=00:10:00 \
      --dependency="afterany:${array_id}" \
      --output="oneRunDminFind_${stem}_${run}_summary_%j.out" \
      --error="oneRunDminFind_${stem}_${run}_summary_%j.err" \
      "$self") || { echo "$ME: submission of the summary job failed" 1>&2; exit 1; }
    summary_id="${summary_id%%;*}"
    echo "Submitted summary job $summary_id, held until array $array_id has finished"
    echo "FRIEDEL=$friedel"
    echo "The table will be in $imagedir/$DMF_OUTDIR/dminFind_summary.txt"
    echo "Check progress with: squeue --me"
    ;;

  # ------------------------------------------------------------------
  # Array mode: one task processes the run with one resolution limit.
  # ------------------------------------------------------------------
  array)
    AUTOXDS="${AUTOXDS:-$AUTOXDS_HOME/autoxds.sh}"
    load_software

    task="${SLURM_ARRAY_TASK_ID:?SLURM_ARRAY_TASK_ID is not set}"
    limit="$(echo "$DMF_LIMITS" | awk -v i="$task" '{ print $i }')"
    if [ -z "$limit" ]; then
      echo "$ME: there is no resolution limit for task $task" 1>&2
      exit 1
    fi
    label="${limit}A"
    root="${DMF_STEM}_${DMF_RUN}"
    base="$DMF_IMAGEDIR/$DMF_OUTDIR"
    work="$base/work_${label}"
    target="$base/${root}_${label}_xds"
    summary_file="$base/${DMF_STEM}aimlessRun${DMF_RUN}_${label}_Summary.txt"

    echo "Test of $limit A for run $DMF_RUN of $DMF_STEM on $(hostname), started $(date)"

    # autoxds always writes to <stem>_<run>_xds in the current directory.
    # Each test therefore works in its own directory, which holds links to
    # the images, so that the tests cannot overwrite one another.
    mkdir -p "$base" || exit 1
    if [ -d "$work" ]; then
      rm -rf "$work"
    fi
    mkdir "$work" || exit 1
    nlinks=0
    for image_file in "$DMF_IMAGEDIR/${root}_"[0-9]*.cbf; do
      [ -e "$image_file" ] || continue
      ln -s "$image_file" "$work/"
      nlinks=$((nlinks + 1))
    done
    if [ "$nlinks" -eq 0 ]; then
      echo "$ME: no images named ${root}_<number>.cbf in $DMF_IMAGEDIR" 1>&2
      exit 1
    fi
    cd "$work" || exit 1

    last_option=""
    if [ -n "${DMF_LAST:-}" ]; then
      last_option="-last $DMF_LAST"
    fi

    # $DMF_CELL and $last_option are left unquoted on purpose so that they
    # split into separate words for autoxds.
    "$AUTOXDS" "${root}_00001.cbf" -highres "$limit" -symm "$DMF_SYMM" \
      -cell $DMF_CELL -friedel "${DMF_FRIEDEL:-true}" $last_option

    cd "$base" || exit 1
    if [ ! -d "$work/${root}_xds" ]; then
      echo "$ME: autoxds did not create ${root}_xds for the $limit A test" 1>&2
      rm -rf "$work"
      exit 1
    fi

    # Keep the output under a name that carries the limit. An earlier result
    # with the same name is kept once, with the suffix _old.
    if [ -d "$target" ]; then
      if [ -d "${target}_old" ]; then
        rm -rf "${target}_old"
      fi
      mv "$target" "${target}_old"
    fi
    mv "$work/${root}_xds" "$target" || exit 1
    rm -rf "$work"

    status=0
    if [ ! -s "$target/${root}_xds.mtz" ]; then
      echo "$ME: the $limit A test has no ${root}_xds.mtz. Indexing, integration, or scaling failed." 1>&2
      status=1
    fi
    aimless_log="$target/${root}_aimless.log"
    rm -f "$summary_file"
    if [ -r "$aimless_log" ]; then
      awk '/SUMMARY_BEGIN/,/SUMMARY_END/' "$aimless_log" > "$summary_file"
    fi
    if [ ! -s "$summary_file" ]; then
      echo "$ME: no summary table for the $limit A test" 1>&2
      rm -f "$summary_file"
      status=1
    else
      echo "Wrote $summary_file"
    fi
    echo "Test of $limit A finished $(date) with exit status $status"
    exit $status
    ;;

  # ------------------------------------------------------------------
  # Summary mode: runs once, after every test has ended.
  # ------------------------------------------------------------------
  summary)
    base="$DMF_IMAGEDIR/$DMF_OUTDIR"
    cd "$base" || { echo "$ME: output directory $base not found" 1>&2; exit 1; }
    table="dminFind_summary.txt"
    cc_min="${DMF_CC_MIN:-0.30}"

    {
      echo "Resolution limit search for run $DMF_RUN of $DMF_STEM"
      echo "Written $(date)"
      echo "Rmeas, I/sd(I), CC(1/2), and completeness are for the outer shell."
      echo "Multiplicity is for all data. AimlessEst is the limit that AIMLESS"
      echo "estimates for that test from CC(1/2) of the half data sets."
      echo
      printf '%-9s %-7s %9s %9s %9s %9s %9s %11s\n' \
        "Dmin(A)" "Status" "Rmeas" "I/sd(I)" "CC(1/2)" "Compl(%)" "Mult" "AimlessEst"
    } > "$table"

    failed=""
    best=""
    for limit in $DMF_LIMITS; do
      file="${DMF_STEM}aimlessRun${DMF_RUN}_${limit}A_Summary.txt"
      if [ -s "$file" ]; then
        rmeas="$(summary_value "$file" "^Rmeas .all I" outer)"
        isig="$(summary_value "$file" "^Mean..I..sd.I.." outer)"
        cc="$(summary_value "$file" "half-set correlation CC" outer)"
        compl="$(summary_value "$file" "^Completeness" outer)"
        mult="$(summary_value "$file" "^Multiplicity" overall)"
        est="$(awk '/from half-dataset correlation CC/ {
          for (i = 1; i < NF; i++) if ($i == "=") { print $(i + 1); exit }
        }' "$file")"
        printf '%-9s %-7s %9s %9s %9s %9s %9s %11s\n' \
          "$limit" "ok" "$rmeas" "$isig" "$cc" "$compl" "$mult" "${est:-NA}" >> "$table"
        # Keep the highest resolution whose outer-shell CC(1/2) passes.
        if awk -v c="$cc" -v m="$cc_min" 'BEGIN { exit !(c ~ /^[0-9.]+$/ && c + 0 >= m + 0) }'; then
          if [ -z "$best" ] || awk -v a="$limit" -v b="$best" 'BEGIN { exit !(a + 0 < b + 0) }'; then
            best="$limit"
          fi
        fi
      else
        printf '%-9s %-7s %9s %9s %9s %9s %9s %11s\n' \
          "$limit" "failed" "NA" "NA" "NA" "NA" "NA" "NA" >> "$table"
        failed="$failed $limit"
      fi
    done

    # The highest resolution that was tested, whichever way the list runs.
    highest="$(echo "$DMF_LIMITS" | tr ' ' '\n' | sort -g | head -n 1)"
    {
      echo
      if [ -n "$best" ]; then
        echo "Suggested limit: $best A. This is the highest resolution tested"
        echo "whose outer shell has a CC(1/2) of at least $cc_min."
        if [ "$best" == "$highest" ]; then
          echo "This is the highest resolution in the search, so the true limit"
          echo "may lie beyond it. Repeat the search with a higher end limit."
        fi
      else
        echo "No test has a CC(1/2) of at least $cc_min in the outer shell."
        echo "Repeat the search at lower resolution."
      fi
      echo "Treat the suggestion as a guide, and inspect the full summary tables"
      echo "in the files named ${DMF_STEM}aimlessRun${DMF_RUN}_<limit>A_Summary.txt."
    } >> "$table"

    cat "$table"
    echo
    echo "Wrote $base/$table"
    if [ -n "$failed" ]; then
      echo "Tests with problems:$failed" 1>&2
      exit 1
    fi
    ;;

  *)
    echo "$ME: unknown DMF_MODE '$mode'" 1>&2
    exit 2
    ;;
esac
