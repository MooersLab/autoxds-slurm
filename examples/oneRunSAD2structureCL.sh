#!/usr/bin/env bash
#SBATCH --job-name=oneRunSAD2structureCL
#SBATCH --partition=32gb_20core
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=20
#SBATCH --mem=28G
#SBATCH --time=04:00:00
#SBATCH --output=oneRunSAD2structureCL_%j.out
#SBATCH --error=oneRunSAD2structureCL_%j.err
#
# Process one run of SAD data with autoxds, then try to solve the structure
# with solve_structure_lite.
#
# Step 1: autoxds with -friedel false keeps the Bijvoet pairs separate.
# Step 2: solve_structure_lite runs SHELXC, SHELXD, and SHELXE on the output
#         of step 1. It looks for the anomalous scatterers and then traces a
#         polyalanine model in both hands.
#
# SHELXC, SHELXD, and SHELXE come with the CCP4 module. If you want to use
# other copies, set SHELX_BIN to the directory that holds them.
#
# Usage:
#   sbatch oneRunSAD2structureCL.sh stem highres symm cell imagedir run anomatom natom [ntry]
# Example:
#   sbatch oneRunSAD2structureCL.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1 Se 8
#
# The first six arguments are the same as for oneRunCL.sh. The last three are
#   anomatom  symbol of the anomalous scatterer, for example Se or S
#   natom     number of anomalous scatterers to find
#   ntry      number of SHELXD tries (optional, default 50)
#
# All images of the run are processed. To stop at an earlier image, set LAST:
#   sbatch --export=ALL,LAST=900 oneRunSAD2structureCL.sh xtal 1.50 198 '...' /path/to/xtal 1 Se 8

ME=oneRunSAD2structureCL.sh

usage() {
  echo "Usage: sbatch $ME stem highres symm cell imagedir run anomatom natom [ntry]"
  echo "Example: sbatch $ME xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1 Se 8"
}

# The cell may arrive as one quoted argument (8 or 9 arguments in total) or
# as six separate words (13 or 14 arguments in total). The second case occurs
# on Sooner, where the job launcher re-splits the quoted cell string.
case $# in
  8|9)
    stem="$1"
    highres="$2"
    symm="$3"
    cell="$4"
    imagedir="$5"
    run="$6"
    anomatom="$7"
    natom="$8"
    ntry="${9:-50}"
    ;;
  13|14)
    stem="$1"
    highres="$2"
    symm="$3"
    cell="$4 $5 $6 $7 $8 $9"
    imagedir="${10}"
    run="${11}"
    anomatom="${12}"
    natom="${13}"
    ntry="${14:-50}"
    ;;
  *)
    echo "$ME: expected 8 or 9 arguments (or 13 or 14 with the cell split into six words), got $#" 1>&2
    usage
    exit 2
    ;;
esac

case "$run" in
  ''|*[!0-9]*|0)
    echo "$ME: the run number must be a positive integer, got '$run'" 1>&2
    exit 2
    ;;
esac
case "$anomatom" in
  ''|*[!A-Za-z]*)
    echo "$ME: the anomalous scatterer must be an element symbol, got '$anomatom'" 1>&2
    exit 2
    ;;
esac
for value in "$natom" "$ntry"; do
  case "$value" in
    ''|*[!0-9]*|0)
      echo "$ME: natom and ntry must be positive integers, got '$value'" 1>&2
      exit 2
      ;;
  esac
done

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
load_software

cd "$imagedir" || { echo "$ME: image directory $imagedir not found" 1>&2; exit 1; }

image="${stem}_${run}_00001.cbf"
if [ ! -f "$image" ]; then
  echo "$ME: first image $image not found in $imagedir" 1>&2
  exit 1
fi

last_option=""
if [ -n "${LAST:-}" ]; then
  last_option="-last $LAST"
fi

echo "Run $run of $stem at $highres A with -friedel false on $(hostname), started $(date)"

# $cell and $last_option are left unquoted on purpose so that they split
# into separate words for autoxds.
"$AUTOXDS" "$image" -highres "$highres" -symm "$symm" -cell $cell -friedel false $last_option

# autoxds exits quietly when indexing, integration, or scaling fails,
# so the output file is the reliable sign of success.
outdir="${stem}_${run}_xds"
if [ ! -s "$outdir/${stem}_${run}_xds.mtz" ]; then
  echo "$ME: autoxds did not write $outdir/${stem}_${run}_xds.mtz" 1>&2
  echo "Indexing, integration, or scaling failed. See the log files in $imagedir/$outdir" 1>&2
  exit 1
fi
echo "autoxds finished $(date)"
echo "The statistics are in $imagedir/$outdir/${stem}_${run}_aimless.log"

# ---------------------------------------------------------------------------
# Step 2: structure solution with solve_structure_lite
# ---------------------------------------------------------------------------
SOLVE="${SOLVE:-$AUTOXDS_HOME/autoxdsfiles/solve_structure_lite}"

if [ -n "${SHELX_BIN:-}" ]; then
  export SHELX_BIN
  export PATH="$SHELX_BIN:$PATH"
fi

if [ ! -f "$SOLVE" ]; then
  echo "$ME: solve_structure_lite not found at $SOLVE. Set SOLVE to its path." 1>&2
  exit 1
fi
missing=""
for program in shelxc shelxd shelxe; do
  command -v "$program" > /dev/null 2>&1 || missing="$missing $program"
done
if [ -n "$missing" ]; then
  echo "$ME: cannot find$missing. They come with the CCP4 module. Check CCP4_MODULE, or set SHELX_BIN to their directory." 1>&2
  exit 1
fi

truncate_mtz="$outdir/${stem}_${run}_truncate.mtz"
if [ ! -s "$truncate_mtz" ]; then
  echo "$ME: $truncate_mtz not found, so the structure solution was skipped" 1>&2
  exit 1
fi

echo "Structure solution with $natom $anomatom sites and $ntry tries, started $(date)"
bash "$SOLVE" "$truncate_mtz" -anomatom "$anomatom" -natom "$natom" -ntry "$ntry"

sites="$outdir/${stem}_${run}_fa.pdb"
if [ ! -s "$sites" ]; then
  echo "$ME: SHELXD did not write $sites. See the SHELX log files in $imagedir/$outdir" 1>&2
  exit 1
fi
echo "Structure solution finished $(date)"
echo "Heavy atom sites: $imagedir/$sites"
echo "Traced models:    $imagedir/$outdir/${stem}_${run}.pdb and ${stem}_${run}_i.pdb"
echo "Compare the two hands in ${stem}_${run}_shelxe.log and ${stem}_${run}_shelxe_i.log"
