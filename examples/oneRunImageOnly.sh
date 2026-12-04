#!/usr/bin/env bash
#SBATCH --job-name=oneRunImageOnly
#SBATCH --partition=32gb_20core
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=20
#SBATCH --mem=28G
#SBATCH --time=04:00:00
#SBATCH --output=oneRunImageOnly_%j.out
#SBATCH --error=oneRunImageOnly_%j.err
#
# Process one run with autoxds, given only the name of the first image.
# No other option is passed, so autoxds and XDS choose the space group, the
# unit cell, and the resolution limit. This suits a first pass on a new
# crystal when the symmetry is not yet known.
#
# Usage:
#   sbatch oneRunImageOnly.sh firstimage
# Examples:
#   sbatch oneRunImageOnly.sh /path/to/xtal/xtal_1_00001.cbf
#   cd /path/to/xtal && sbatch /path/to/oneRunImageOnly.sh xtal_1_00001.cbf
#
# The image name may be an absolute path or a path relative to the directory
# from which the job is submitted. The job runs in the directory of the
# image, and the output goes to <stem>_<run>_xds in that directory.
#
# All images of the run are processed. To stop at an earlier image, set LAST:
#   sbatch --export=ALL,LAST=900 oneRunImageOnly.sh /path/to/xtal/xtal_1_00001.cbf

ME=oneRunImageOnly.sh

usage() {
  echo "Usage: sbatch $ME firstimage"
  echo "Example: sbatch $ME /path/to/xtal/xtal_1_00001.cbf"
}

if [ $# -ne 1 ]; then
  echo "$ME: expected 1 argument, the name of the first image, got $#" 1>&2
  usage
  exit 2
fi

firstimage="$1"
if [ ! -f "$firstimage" ]; then
  echo "$ME: first image $firstimage not found" 1>&2
  exit 1
fi

imagedir="$(cd "$(dirname "$firstimage")" && pwd)"
image="$(basename "$firstimage")"

# The output directory of autoxds is named after the image name without its
# extension and without its last field, which is the image number or the
# word master. For example, xtal_1_00001.cbf and xtal_1_master.h5 both give
# xtal_1_xds.
name="${image%.*}"
prefix="${name%_*}"
if [ "$prefix" == "$name" ] || [ -z "$prefix" ]; then
  echo "$ME: the image name $image does not have the form <stem>_<run>_<number>.<ext>" 1>&2
  exit 2
fi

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

last_option=""
if [ -n "${LAST:-}" ]; then
  last_option="-last $LAST"
fi

echo "Image $image in $imagedir with the autoxds defaults on $(hostname), started $(date)"

# $last_option is left unquoted on purpose so that it splits into separate
# words for autoxds.
"$AUTOXDS" "$image" $last_option

# autoxds exits quietly when indexing, integration, or scaling fails,
# so the output file is the reliable sign of success.
outdir="${prefix}_xds"
if [ ! -s "$outdir/${prefix}_xds.mtz" ]; then
  echo "$ME: autoxds did not write $outdir/${prefix}_xds.mtz" 1>&2
  echo "Indexing, integration, or scaling failed. See the log files in $imagedir/$outdir" 1>&2
  exit 1
fi
echo "autoxds finished $(date)"
echo "The statistics are in $imagedir/$outdir/${prefix}_aimless.log"
