#!/usr/bin/env bash
#SBATCH --job-name=oneRunSAD
#SBATCH --partition=32gb_20core
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=20
#SBATCH --mem=28G
#SBATCH --time=04:00:00
#SBATCH --output=oneRunSAD_%j.out
#SBATCH --error=oneRunSAD_%j.err
#
# Process one run of SAD data with autoxds.
# Friedel's law is taken as false, so the Bijvoet pairs are kept separate
# and the anomalous differences are preserved.
#
# All images of the run are processed. Add -last N to the autoxds call to
# stop at image N.
#
# Edit the three settings below, then submit with:
#   sbatch oneRunSAD.sbatch

IMAGEDIR=/path/to/xtal            # directory that holds the images
FIRST_IMAGE=xtal_1_00001.cbf      # first image of the run
AUTOXDS="$HOME/software/autoxds4sooner/autoxds.sh"

export PATH="$HOME/software/XDS-gfortran_Linux_x86_64:/opt/oscer/software-el9/ccp4/9.0.005/ccp4-9/bin:$PATH"

cd "$IMAGEDIR" || exit 1

"$AUTOXDS" "$FIRST_IMAGE" -highres 1.50 -symm 198 \
  -cell 114.10 114.10 114.10 90.00 90.00 90.00 -friedel false
