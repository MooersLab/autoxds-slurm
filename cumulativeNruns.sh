#!/usr/bin/env bash
#SBATCH --job-name=cumulativeNruns
#SBATCH --partition=32gb_20core
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=20
#SBATCH --mem=28G
#SBATCH --time=24:00:00
#SBATCH --output=cumulativeNruns_%j.out
#SBATCH --error=cumulativeNruns_%j.err
#
# Serial processing of X runs with autoxds on Sooner at OSCER.
# Runs 1 to X are processed one after another, and multiscale is run after
# each run from run 2 onward, which gives the cumulative merge series.
# Before each merge the runs are screened. A run that failed to process or
# that has a deviant space group is left out of the merge.
#
# Usage:
#   sbatch cumulativeNruns.sh stemFileName highres symm cell imagedir nruns
# Example:
#   sbatch cumulativeNruns.sh 3174p 0.815 97 '28.86 28.86 72.35 90.00 90.00 90.00' /scratch/$USER/3174p 32
#
# For anomalous data such as SAD, keep the Bijvoet pairs separate by setting
# FRIEDEL to false (the default is true):
#   sbatch --export=ALL,FRIEDEL=false cumulativeNruns.sh xtal 1.50 198 '...' /path/to/xtal 8
#
# XDS, Durin, and CCP4 are loaded with "module load XDS/20260616",
# "module load durin/2026.08-GCCcore-14.3.0", and "module load ccp4/9.0.005".
# Set XDS_MODULE, DURIN_MODULE, or CCP4_MODULE to load another version, or
# to an empty string to use the programs from your PATH.
#
# The helper scripts autoxds.sh and multiscale.sh are taken from AUTOXDS_HOME,
# which defaults to ~/software/autoxds4sooner, or to autoxds4mac on a Mac.
#
# To resume after a time limit, set START to the first unfinished run:
#   sbatch --export=ALL,START=19 cumulativeNruns.sh 3174p 0.815 97 '...' /scratch/$USER/3174p 32

set -uo pipefail

usage() {
  echo "Usage: cumulativeNruns.sh stemFileName highres symm cell imagedir nruns"
  echo "Example: cumulativeNruns.sh 3174p 0.815 97 '28.86 28.86 72.35 90.00 90.00 90.00' /scratch/\$USER/3174p 32"
}

# The cell may arrive as one quoted argument (6 arguments in total) or as
# six separate words (11 arguments in total). The second case occurs on
# Sooner, where the job launcher re-splits the quoted cell string.
if [ $# -eq 6 ]; then
  stem="$1"
  highres="$2"
  symm="$3"
  cell="$4"
  imagedir="$5"
  nruns="$6"
elif [ $# -eq 11 ]; then
  stem="$1"
  highres="$2"
  symm="$3"
  cell="$4 $5 $6 $7 $8 $9"
  imagedir="${10}"
  nruns="${11}"
else
  echo "$0: expected 6 arguments (or 11 with the cell split into six words), got $#" 1>&2
  i=0
  for arg in "$@"; do
    i=$((i + 1))
    echo "  argument $i: '$arg'" 1>&2
  done
  usage
  exit 2
fi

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

START="${START:-1}"

# FRIEDEL=true merges the Bijvoet pairs. FRIEDEL=false keeps them separate.
case "${FRIEDEL:-true}" in
  [Tt][Rr][Uu][Ee]) FRIEDEL=true ;;
  [Ff][Aa][Ll][Ss][Ee]) FRIEDEL=false ;;
  *)
    echo "$0: FRIEDEL must be true or false, got '${FRIEDEL}'" 1>&2
    exit 2
    ;;
esac
NIMAGES="${NIMAGES:-1800}"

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

AUTOXDS="${AUTOXDS:-$AUTOXDS_HOME/autoxds.sh}"
MULTISCALE="${MULTISCALE:-$AUTOXDS_HOME/multiscale.sh}"
load_software

# Merge directory names follow the original vale32.sh:
#   runs 2 to 17   -> one2, one23, ..., one234567891011121314151617
#   runs 18 onward -> one1718, one171819, ...
# Every merge is cumulative over all of the runs processed so far.
mergedir_name() {
  local n="$1" name i
  if [ "$n" -le 17 ]; then
    name="one"
    for ((i = 2; i <= n; i++)); do name="${name}${i}"; done
  else
    name="one17"
    for ((i = 18; i <= n; i++)); do name="${name}${i}"; done
  fi
  echo "$name"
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

cd "$imagedir" || exit 1

echo "Job ${SLURM_JOB_ID:-local} on $(hostname), runs $START to $nruns in $imagedir, started $(date)"
echo "FRIEDEL=$FRIEDEL"
failed=""

for ((run = START; run <= nruns; run++)); do
  image="${stem}_${run}_00001.cbf"
  echo "=== Run $run of $nruns: autoxds started $(date) ==="

  if [ ! -f "$image" ]; then
    echo "Run $run: first image $image not found, skipped" 1>&2
    failed="$failed $run"
    continue
  fi

  # $cell is left unquoted on purpose so that the six cell parameters
  # are passed as six words, as in the original vale32.sh.
  run_ok=1
  if ! "$AUTOXDS" "$image" -end "$NIMAGES" -highres "$highres" -symm "$symm" -cell $cell -friedel "$FRIEDEL"; then
    echo "Run $run: autoxds returned an error" 1>&2
    run_ok=0
  fi
  # autoxds exits quietly when indexing, integration, or scaling fails,
  # so the output file is the reliable sign of success.
  if [ ! -s "$(run_mtz "$stem" "$run")" ]; then
    echo "Run $run: no $(run_mtz "$stem" "$run"), so this run will be left out of the merges" 1>&2
    run_ok=0
  fi
  if [ "$run_ok" -eq 0 ]; then
    failed="$failed $run"
  fi

  if [ "$run" -ge 2 ]; then
    mergedir="$(mergedir_name "$run")"
    echo "=== Run $run of $nruns: multiscale into $mergedir started $(date) ==="
    merge_accepted "$stem" "$symm" "$run" "$imagedir" "$mergedir"
    last_omitted="$omitted"
  fi
done

echo "Finished $(date)"
if [ -n "${last_omitted:-}" ]; then
  echo "Runs left out of the last merge:$last_omitted" 1>&2
fi
if [ -n "$failed" ]; then
  echo "Runs with problems:$failed" 1>&2
  exit 1
fi
