#!/usr/bin/env bash
#
# parallelNruns.sh
#
# Process N runs in parallel with autoxds as a SLURM job array on Sooner,
# wait until every run has finished, then merge all of the runs once with
# multiscale. Before the merge the runs are screened. A run that failed to
# process or that has a deviant space group is left out of the merge.
#
# Run this script directly on a login node. Do not submit it with sbatch.
# The script submits two job arrays itself:
#   1. an array with one task per run (autoxds), and
#   2. an array with one task per merge (multiscale), which SLURM holds until
#      the whole first array is done.
# By default there is one merge, of all of the runs. Set MERGE_EVERY=Y to
# also merge runs 1 to Y, 1 to 2Y, and so on. These merges run in parallel.
#
# Usage:
#   ./parallelNruns.sh stemFileName highres symm cell imagedir nruns
# Example:
#   ./parallelNruns.sh 3829 0.70 94 '36.26 36.26 74.41 90.00 90.00 90.00' \
#       /ourdisk/hpc/bmooers/bmooers/dont_archive/3829 15
#
# Optional settings, given as environment variables before the command:
#   PARTITION  partition for the autoxds tasks      (default 32gb_20core)
#   CPUS       cores per autoxds task               (default 20)
#   MEM        memory per autoxds task              (default 28G)
#   TIME       time limit per autoxds task          (default 04:00:00)
#   MAXPAR     most tasks to run at once, 0 = all   (default 0)
#   MERGE_PARTITION, MERGE_CPUS, MERGE_MEM, MERGE_TIME
#              the same for the merge job           (PARTITION, 4, 8G, 24:00:00)
#              The time for one merge grows as the square of the number
#              of runs, so large merges need the long time limit.
#   MERGE_EVERY  merge after every Y runs, 0 = only the
#              final merge of all runs              (default 0)
#   MERGE_MAXPAR most merges to run at once, 0 = all (default 0)
#   MERGEDIR   name of the final merge directory    (default runs1to<nruns>)
#              Earlier merges are named runs1to<K>.
#   NIMAGES    images per run                       (default 1800)
#   FRIEDEL    true merges the Bijvoet pairs, false keeps
#              them separate for anomalous data     (default true)
#   XDS_MODULE module that supplies XDS            (default XDS/20260616)
#   DURIN_MODULE module that supplies Durin        (default durin/2026.08-GCCcore-14.3.0)
#   CCP4_MODULE module that supplies CCP4          (default ccp4/9.0.005)
#              Set any of these to an empty string to use the programs from
#              your PATH.
#   AUTOXDS, MULTISCALE
#              paths to the two programs            (in AUTOXDS_HOME)
#   AUTOXDS_HOME directory of autoxds.sh and multiscale.sh
#              (~/software/autoxds4sooner, or autoxds4mac on a Mac)
# Example:
#   MAXPAR=8 TIME=02:00:00 ./parallelNruns.sh 3829 0.70 94 '...' /path/3829 15

set -uo pipefail

usage() {
  echo "Usage: parallelNruns.sh stemFileName highres symm cell imagedir nruns"
  echo "Example: parallelNruns.sh 3829 0.70 94 '36.26 36.26 74.41 90.00 90.00 90.00' /ourdisk/hpc/bmooers/bmooers/dont_archive/3829 15"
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

setup_programs() {
  AUTOXDS="${AUTOXDS:-$AUTOXDS_HOME/autoxds.sh}"
  MULTISCALE="${MULTISCALE:-$AUTOXDS_HOME/multiscale.sh}"
  load_software
}

# ---------------------------------------------------------------------------
# Screening of the runs before each merge
#
# A run is left out of the merge in two cases:
#   1. It has no <stem>_<run>_xds/<stem>_<run>_xds.mtz file. autoxds does not
#      write this file when indexing, integration, or scaling fails.
#   2. Its space group differs from the reference space group. The reference
#      is the most common space group among the runs. A tie goes to the
#      space group given on the command line.
# The accepted runs are passed to multiscale one by one with -data, so runs
# from other stems or from earlier processing are never picked up.
# ---------------------------------------------------------------------------
run_mtz() {
  echo "${1}_${2}_xds/${1}_${2}_xds.mtz"
}

mtz_spacegroup() {
  mtzdmp "$1" 2>/dev/null | awk '/\* Space group/ {gsub(/\)/, ""); print $NF; exit}'
}

# screen_runs STEM SYMM LAST
# Screens runs 1 to LAST and sets these variables:
#   accepted       array of the run directories to merge
#   omitted        list of the run numbers that were left out
#   ref_group      reference space group number
#   screen_report  one line per run, for the log
screen_runs() {
  local s="$1" want="$2" last="$3" r mtz sg i
  local -a have_runs=() have_groups=()
  accepted=()
  omitted=""
  ref_group=""
  screen_report=""

  for ((r = 1; r <= last; r++)); do
    mtz="$(run_mtz "$s" "$r")"
    if [ ! -s "$mtz" ]; then
      screen_report+="  run $r: OMITTED, no $mtz (indexing, integration, or scaling failed)"$'\n'
      omitted="$omitted $r"
      continue
    fi
    sg="$(mtz_spacegroup "$mtz")"
    have_runs+=("$r")
    have_groups+=("${sg:-unknown}")
  done

  if [ ${#have_runs[@]} -eq 0 ]; then
    return
  fi

  ref_group="$(printf '%s\n' "${have_groups[@]}" | awk -v want="$want" '
    { n[$1]++; if (!($1 in first)) first[$1] = NR }
    END {
      best = ""
      for (g in n) {
        if (best == "" || n[g] > n[best] ||
            (n[g] == n[best] && (g == want || (best != want && first[g] < first[best])))) {
          best = g
        }
      }
      print best
    }')"

  for ((i = 0; i < ${#have_runs[@]}; i++)); do
    r="${have_runs[$i]}"
    sg="${have_groups[$i]}"
    if [ "$sg" == "$ref_group" ]; then
      accepted+=("${s}_${r}_xds")
      screen_report+="  run $r: used, space group $sg"$'\n'
    else
      screen_report+="  run $r: OMITTED, space group $sg differs from the reference $ref_group"$'\n'
      omitted="$omitted $r"
    fi
  done

  screen_report="$(printf '%s' "$screen_report" | sort -t' ' -k4,4n)"$'\n'

  if [ "$ref_group" == "unknown" ]; then
    screen_report+="  WARNING: mtzdmp could not read the space groups, so they were not compared"$'\n'
  elif [ "$ref_group" != "$want" ]; then
    screen_report+="  WARNING: the reference space group $ref_group differs from the requested $want"$'\n'
  fi
}

# merge_accepted STEM SYMM LAST IMAGEDIR MERGEDIR
# Screens the runs, then merges the accepted runs with multiscale.
# Returns 0 when the merged file was written.
merge_accepted() {
  local s="$1" want="$2" last="$3" idir="$4" mdir="$5" d
  local -a data_args=()

  screen_runs "$s" "$want" "$last"
  echo "Screening of runs 1 to $last for $mdir:"
  printf '%s' "$screen_report"
  echo "  accepted ${#accepted[@]} of $last runs, reference space group ${ref_group:-none}"

  if [ ${#accepted[@]} -lt 2 ]; then
    echo "  fewer than two accepted runs, so the merge into $mdir was skipped" 1>&2
    return 1
  fi

  for d in "${accepted[@]}"; do
    data_args+=(-data "$d")
  done

  "$MULTISCALE" -dir "$idir" -mergedir "$mdir" -friedel "$FRIEDEL" "${data_args[@]}"

  if [ -d "$mdir" ]; then
    {
      echo "Runs screened for $mdir on $(date)"
      printf '%s' "$screen_report"
    } > "$mdir/runs_screened.txt"
  fi
  if [ ! -s "$mdir/merge_aimless.mtz" ]; then
    echo "  multiscale did not write $mdir/merge_aimless.mtz. See the logs in $mdir" 1>&2
    return 1
  fi
  return 0
}

# The script calls itself through sbatch. PNR_MODE tells each copy what to do.
# The settings travel to the jobs as PNR_ environment variables, not as
# arguments, because the Sooner job launcher splits quoted arguments.
mode="${PNR_MODE:-submit}"

case "$mode" in

  # ------------------------------------------------------------------
  # Submit mode: runs on the login node and submits the two jobs.
  # ------------------------------------------------------------------
  submit)
    if [ -n "${SLURM_JOB_ID:-}" ]; then
      echo "$0: run this script directly (./parallelNruns.sh ...), not with sbatch" 1>&2
      exit 2
    fi
    if [ $# -ne 6 ]; then
      echo "$0: expected 6 arguments, got $#" 1>&2
      usage
      exit 2
    fi

    stem="$1"
    highres="$2"
    symm="$3"
    cell="$4"
    imagedir="$5"
    nruns="$6"

    case "$nruns" in
      ''|*[!0-9]*|0)
        echo "$0: the number of runs must be a positive integer, got '$nruns'" 1>&2
        usage
        exit 2
        ;;
    esac
    if [ ! -d "$imagedir" ]; then
      echo "$0: image directory $imagedir not found" 1>&2
      exit 1
    fi
    imagedir="$(cd "$imagedir" && pwd)"

    # FRIEDEL=true merges the Bijvoet pairs. FRIEDEL=false keeps them separate.
    case "${FRIEDEL:-true}" in
      [Tt][Rr][Uu][Ee]) friedel=true ;;
      [Ff][Aa][Ll][Ss][Ee]) friedel=false ;;
      *)
        echo "$0: FRIEDEL must be true or false, got '${FRIEDEL}'" 1>&2
        exit 2
        ;;
    esac

    merge_every="${MERGE_EVERY:-0}"
    case "$merge_every" in
      ''|*[!0-9]*)
        echo "$0: MERGE_EVERY must be 0 or a positive integer, got '$merge_every'" 1>&2
        exit 2
        ;;
    esac

    # Merge points: the number of the last run in each merge. A merge needs
    # at least two runs, and the final merge of all runs is always included.
    merge_points=""
    if [ "$merge_every" -gt 0 ]; then
      for ((k = merge_every; k < nruns; k += merge_every)); do
        if [ "$k" -ge 2 ]; then
          merge_points="${merge_points}${k},"
        fi
      done
    fi
    merge_points="${merge_points}${nruns}"

    partition="${PARTITION:-32gb_20core}"
    cpus="${CPUS:-20}"
    mem="${MEM:-28G}"
    timelimit="${TIME:-04:00:00}"
    maxpar="${MAXPAR:-0}"
    merge_partition="${MERGE_PARTITION:-$partition}"
    merge_cpus="${MERGE_CPUS:-4}"
    merge_mem="${MERGE_MEM:-8G}"
    merge_time="${MERGE_TIME:-24:00:00}"
    merge_maxpar="${MERGE_MAXPAR:-0}"

    array_spec="1-${nruns}"
    if [ "$maxpar" != "0" ]; then
      array_spec="${array_spec}%${maxpar}"
    fi

    self="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"

    export PNR_STEM="$stem"
    export PNR_HIGHRES="$highres"
    export PNR_SYMM="$symm"
    export PNR_CELL="$cell"
    export PNR_IMAGEDIR="$imagedir"
    export PNR_NRUNS="$nruns"
    export PNR_NIMAGES="${NIMAGES:-1800}"
    export PNR_FRIEDEL="$friedel"
    export PNR_MERGEDIR="${MERGEDIR:-runs1to${nruns}}"

    # Job 1: the array, one autoxds task per run.
    export PNR_MODE=array
    array_id=$(sbatch --parsable --export=ALL \
      --job-name="pNr_${stem}" \
      --partition="$partition" --nodes=1 --ntasks=1 \
      --cpus-per-task="$cpus" --mem="$mem" --time="$timelimit" \
      --array="$array_spec" \
      --output="parallelNruns_${stem}_%A_%a.out" \
      --error="parallelNruns_${stem}_%A_%a.err" \
      "$self") || { echo "$0: submission of the job array failed" 1>&2; exit 1; }
    array_id="${array_id%%;*}"
    echo "Submitted autoxds job array $array_id (tasks $array_spec) to $partition"

    # Job 2: the merges, one array task per merge point. The task number is
    # the last run in that merge. afterany makes SLURM hold the merges until
    # every autoxds task has ended, so they still run if one of the runs fails.
    merge_spec="$merge_points"
    if [ "$merge_maxpar" != "0" ]; then
      merge_spec="${merge_spec}%${merge_maxpar}"
    fi
    export PNR_MODE=merge
    merge_id=$(sbatch --parsable --export=ALL \
      --job-name="pNr_${stem}_merge" \
      --partition="$merge_partition" --nodes=1 --ntasks=1 \
      --cpus-per-task="$merge_cpus" --mem="$merge_mem" --time="$merge_time" \
      --array="$merge_spec" \
      --dependency="afterany:${array_id}" \
      --output="parallelNruns_${stem}_merge_%A_%a.out" \
      --error="parallelNruns_${stem}_merge_%A_%a.err" \
      "$self") || { echo "$0: submission of the merge jobs failed" 1>&2; exit 1; }
    merge_id="${merge_id%%;*}"
    echo "Submitted multiscale job array $merge_id, held until array $array_id has finished"
    echo "Merges after runs: ${merge_points//,/ }"
    echo "FRIEDEL=$friedel"
    echo "Final merged output will be in $imagedir/$PNR_MERGEDIR"
    echo "Check progress with: squeue --me"
    ;;

  # ------------------------------------------------------------------
  # Array mode: one task of the job array processes one run.
  # ------------------------------------------------------------------
  array)
    setup_programs
    run="${SLURM_ARRAY_TASK_ID:?SLURM_ARRAY_TASK_ID is not set}"
    image="${PNR_STEM}_${run}_00001.cbf"

    cd "$PNR_IMAGEDIR" || exit 1
    echo "Run $run of $PNR_NRUNS on $(hostname), started $(date)"

    if [ ! -f "$image" ]; then
      echo "Run $run: first image $image not found in $PNR_IMAGEDIR" 1>&2
      exit 1
    fi

    # $PNR_CELL is left unquoted on purpose so that the six cell parameters
    # are passed to autoxds as six words.
    "$AUTOXDS" "$image" -end "$PNR_NIMAGES" -highres "$PNR_HIGHRES" \
      -symm "$PNR_SYMM" -cell $PNR_CELL -friedel "${PNR_FRIEDEL:-true}"
    status=$?
    # autoxds exits quietly when indexing, integration, or scaling fails,
    # so the output file is the reliable sign of success.
    if [ ! -s "$(run_mtz "$PNR_STEM" "$run")" ]; then
      echo "Run $run: no $(run_mtz "$PNR_STEM" "$run"), so this run will be left out of the merge" 1>&2
      status=1
    fi
    echo "Run $run finished $(date) with exit status $status"
    exit $status
    ;;

  # ------------------------------------------------------------------
  # Merge mode: one task per merge point, after every autoxds task has ended.
  # The task number is the last run to include in this merge.
  # ------------------------------------------------------------------
  merge)
    setup_programs
    cd "$PNR_IMAGEDIR" || exit 1
    last="${SLURM_ARRAY_TASK_ID:-$PNR_NRUNS}"
    if [ "$last" -eq "$PNR_NRUNS" ]; then
      mergedir="$PNR_MERGEDIR"
    else
      mergedir="runs1to${last}"
    fi
    echo "Merge of runs 1 to $last into $mergedir on $(hostname), started $(date)"

    FRIEDEL="${PNR_FRIEDEL:-true}"
    merge_accepted "$PNR_STEM" "$PNR_SYMM" "$last" "$PNR_IMAGEDIR" "$mergedir"
    status=$?
    echo "Merge finished $(date)"
    if [ -n "$omitted" ]; then
      echo "Runs left out of the merge:$omitted" 1>&2
    fi
    if [ $status -ne 0 ] || [ -n "$omitted" ]; then
      exit 1
    fi
    ;;

  *)
    echo "$0: unknown PNR_MODE '$mode'" 1>&2
    exit 2
    ;;
esac
