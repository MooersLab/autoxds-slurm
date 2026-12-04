![Version](https://img.shields.io/static/v1?label=autoxds-slurm&message=0.6.0&color=brightcolor)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://opensource.org/licenses/MIT)
[![Bash](https://img.shields.io/badge/Bash-4.0+-4EAA25.svg)](https://www.gnu.org/software/bash/)

# autoxds-slurm

Run the SSRL `autoxds` and `multiscale` scripts on a SLURM cluster to process
multi-run X-ray diffraction data sets. The scripts in this repository process
any number of runs from one crystal, either one after another with a merge
after each run or all at once as a job array with one merge at the end. They
were written for the Sooner supercomputer at the OU Supercomputing Center for
Education and Research (OSCER), and they are meant for crystallographers who
collect many runs from one crystal and want to use a queue system and parallel 
processing that are not available at SSRL. The scripts also run on the Mac with [autoxds4mac](https://github.com/MooersLab/autoxds4mac). They even work with the ancient macOS version of Bash.

## Features

- Process one run from the command line, for native data, for SAD data, and
  for SAD data followed by structure solution with SHELX (`examples`).
- Process one run from the name of its first image alone, for a first pass
  on a new crystal (`examples/oneRunImageOnly.sh`).
- Find the high-resolution limit of a run with a job array that tests a
  series of limits and tabulates the outer-shell statistics
  (`oneRunDminFind.sh`).
- Choose the limit from that search with your own criteria, such as a
  CC(1/2) of 0.30 or an I/sigma of 1.5 or 2.0, stated in plain English and
  read by a local language model through Ollama (`oneRunDminSelect.sh`).
- Process N runs in series and merge after each added run, which gives a
  cumulative series of merged data sets (`cumulativeNruns.sh`).
- Process N runs in parallel as a SLURM job array and merge once when every
  run has finished (`parallelNruns.sh`).
- Merge after every Y runs with `MERGE_EVERY=Y`, with the merges themselves
  running in parallel.
- Screen the runs before every merge and leave out a run that failed to
  index, integrate, or scale.
- Leave out a run whose space group differs from that of the other runs.
- Write a screening report for each merge that lists the runs that were used
  and the runs that were omitted.
- Keep the Bijvoet pairs separate for anomalous data with one setting,
  `FRIEDEL=false`.
- Resume a serial job from any run after a time limit.
- Set the partition, cores, memory, and time limit from the command line
  without editing a script.
- Load XDS, Durin, and CCP4 as environment modules, with the versions set by
  `XDS_MODULE`, `DURIN_MODULE`, and `CCP4_MODULE`.
- Run everything on a Mac without SLURM, with autoxds4mac and a small
  stand-in for `sbatch` (`mac/sbatch`).
- Test the logic of the scripts on a laptop without SLURM, XDS, or CCP4.

## Prerequisites

- Bash. The scripts are written to run with bash 3.2 and later, which
  includes the bash of macOS.
- A SLURM cluster (`sbatch`, `squeue`, `sacct`, and `seff`).
- [XDS](https://xds.mr.mpg.de/) (`xds_par` and `xscale_par`). On Sooner the
  scripts load it with `module load XDS/20260616`.
- [Durin](https://github.com/DiamondLightSource/durin), the plugin that XDS
  depends upon to read HDF5 images. On Sooner the scripts load it with
  `module load durin/2026.08-GCCcore-14.3.0`.
- [CCP4](https://www.ccp4.ac.uk/) (`pointless`, `aimless`, `truncate`, and
  `mtzdmp`). On Sooner the scripts load it with `module load ccp4/9.0.005`.
- The bash ports of the SSRL scripts `autoxds.sh` and `multiscale.sh`. The
  scripts expect them in `~/software/autoxds4sooner`, or in
  [autoxds4mac](https://github.com/MooersLab/autoxds4mac) on a Mac. Set
  `AUTOXDS_HOME` to another folder.
- SHELXC, SHELXD, and SHELXE, which come with CCP4, and the SSRL script
  `solve_structure_lite`. These are needed only for the structure-solution
  examples.
- Optionally, the bash functions in
  [aimless-summary-table-extraction](https://github.com/MooersLab/aimless-summary-table-extraction)
  for examining the results of resolution tests.
- Diffraction images named `<stem>_<run>_<image number>.cbf`, for example
  `xtal_1_00001.cbf` for the first image of run 1.
- Python 3 and [Ollama](https://ollama.com/) with at least one model. These
  are needed only to choose the resolution limit with `oneRunDminSelect.sh`.
  Python 3 alone suffices when the criteria are in the structured form.
- Python 3 with the `graphviz` package and the Graphviz program `dot`. These
  are needed only to redraw the flowcharts.

## Installation

Clone the repository on the cluster and make the scripts executable.

```bash
git clone https://github.com/MooersLab/autoxds-slurm.git
cd autoxds-slurm
chmod +x cumulativeNruns.sh parallelNruns.sh oneRunDminFind.sh oneRunDminSelect.sh
```

Add the directory to your `PATH` if you want to run the scripts from the
directory that holds your images.

```bash
export PATH="$HOME/autoxds-slurm:$PATH"
```

Check the installation by running the tests. They do not submit any jobs.

```bash
bash tests/run_tests.sh
```

## Usage

Both scripts take the same six arguments.

```text
stem  highres  symm  cell  imagedir  nruns
```

| Argument   | Meaning                                            | Example                                     |
|:-----------|:---------------------------------------------------|:--------------------------------------------|
| `stem`     | Image file name before the run number              | `xtal`                                      |
| `highres`  | High-resolution limit in Angstroms                 | `1.50`                                      |
| `symm`     | Space group number                                 | `198`                                       |
| `cell`     | Unit cell in quotation marks                       | `'114.10 114.10 114.10 90.00 90.00 90.00'`  |
| `imagedir` | Directory that holds the images                    | `/path/to/xtal`                             |
| `nruns`    | Number of runs                                     | `8`                                         |

Submit the serial script with `sbatch`.

```bash
sbatch cumulativeNruns.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 8
```

Run the parallel script directly on a login node. It submits its own jobs.

```bash
./parallelNruns.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 8
```

The single-run scripts in `examples` take the same arguments, with the run
number in place of the number of runs.

```bash
sbatch examples/oneRunCL.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1
```

`examples/oneRunImageOnly.sh` takes only the name of the first image and
leaves every other choice to `autoxds`.

```bash
sbatch examples/oneRunImageOnly.sh /path/to/xtal/xtal_1_00001.cbf
```

`oneRunDminFind.sh` searches for the high-resolution limit of one run. Run it
directly on a login node.

```bash
./oneRunDminFind.sh xtal 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1 2.00 1.50 5
```

| Script                                | Purpose                                              | How to start it |
|:--------------------------------------|:-----------------------------------------------------|:----------------|
| `examples/oneRun.sh`                  | One run of native data, settings edited in the file  | `sbatch`        |
| `examples/oneRunSAD.sh`               | One run of SAD data, settings edited in the file     | `sbatch`        |
| `examples/oneRunSAD2structure.sh`     | One run of SAD data and structure solution, settings edited in the file | `sbatch` |
| `examples/oneRunCL.sh`                | One run of native data, settings on the command line | `sbatch`        |
| `examples/oneRunSADCL.sh`             | One run of SAD data, settings on the command line    | `sbatch`        |
| `examples/oneRunSAD2structureCL.sh`   | One run of SAD data and structure solution, settings on the command line | `sbatch` |
| `examples/oneRunImageOnly.sh`         | One run from the name of the first image alone       | `sbatch`        |
| `oneRunDminFind.sh`                   | Search for the high-resolution limit of one run      | Run directly    |
| `oneRunDminSelect.sh`                 | Choose the limit from that search with your criteria | `sbatch`        |
| `cumulativeNruns.sh`                  | N runs in series with a merge after each run         | `sbatch`        |
| `parallelNruns.sh`                    | N runs in parallel with one merge or a merge series  | Run directly    |

The [tutorial](#tutorial) explains when to use each script.

## Configuration

`parallelNruns.sh` reads its SLURM settings from environment variables. Place
them before the command.

```bash
MAXPAR=4 TIME=02:00:00 ./parallelNruns.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 8
```

| Variable          | Description                                    | Default                                    |
|:------------------|:-----------------------------------------------|:-------------------------------------------|
| `PARTITION`       | Partition for the autoxds tasks                | `32gb_20core`                              |
| `CPUS`            | Cores per autoxds task                         | `20`                                       |
| `MEM`             | Memory per autoxds task                        | `28G`                                      |
| `TIME`            | Time limit per autoxds task                    | `04:00:00`                                 |
| `MAXPAR`          | Most tasks to run at once, where 0 means all   | `0`                                        |
| `MERGE_PARTITION` | Partition for the merge jobs                   | value of `PARTITION`                       |
| `MERGE_CPUS`      | Cores per merge job                            | `4`                                        |
| `MERGE_MEM`       | Memory per merge job                           | `8G`                                       |
| `MERGE_TIME`      | Time limit per merge job                       | `24:00:00`                                 |
| `MERGE_EVERY`     | Merge after every Y runs, where 0 means only the final merge | `0`                          |
| `MERGE_MAXPAR`    | Most merges to run at once, where 0 means all  | `0`                                        |
| `MERGEDIR`        | Name of the final merge directory              | `runs1to<nruns>`                           |
| `FRIEDEL`         | `true` merges the Bijvoet pairs, `false` keeps them separate | `true`                       |
| `NIMAGES`         | Value passed to `autoxds` with `-end` (see the note below) | `1800`                         |
| `XDS_MODULE`      | Module that supplies XDS                       | `XDS/20260616`                             |
| `DURIN_MODULE`    | Module that supplies the Durin plugin for XDS  | `durin/2026.08-GCCcore-14.3.0`             |
| `CCP4_MODULE`     | Module that supplies CCP4 and SHELX            | `ccp4/9.0.005`                             |
| `AUTOXDS_HOME`    | Folder of `autoxds.sh` and `multiscale.sh`     | `~/software/autoxds4sooner`                |
| `AUTOXDS`         | Path to `autoxds.sh`                           | `$AUTOXDS_HOME/autoxds.sh`                 |
| `MULTISCALE`      | Path to `multiscale.sh`                        | `$AUTOXDS_HOME/multiscale.sh`              |

`cumulativeNruns.sh` takes its SLURM settings from the `#SBATCH` lines at
the top of the file. Override them on the `sbatch` command line.

```bash
sbatch --partition=mooerslab --cpus-per-task=24 --mem=30G --time=3-00:00:00 \
  cumulativeNruns.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 8
```

It also reads `START`, `FRIEDEL`, `NIMAGES`, `XDS_MODULE`, `DURIN_MODULE`,
`CCP4_MODULE`, `AUTOXDS`, and `MULTISCALE` from the environment. Pass them with `--export`.

```bash
sbatch --export=ALL,START=5 cumulativeNruns.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 8
```

Both scripts pass the value of `NIMAGES` to `autoxds` with `-end`. The
current `autoxds` has no `-end` option and ignores it, so every image of each
run is processed whatever the value of `NIMAGES`.

### The XDS, Durin, and CCP4 modules

Every script loads three modules, in this order, before it calls `autoxds`.

```bash
module load XDS/20260616
module load durin/2026.08-GCCcore-14.3.0
module load ccp4/9.0.005
```

Durin is the plugin that XDS depends upon to read HDF5 images. The CCP4 module supplies POINTLESS, AIMLESS, TRUNCATE, and MTZDMP, and also
the SHELX programs that the structure-solution examples use. Set
`XDS_MODULE`, `DURIN_MODULE`, or `CCP4_MODULE` to load another version.

```bash
XDS_MODULE=XDS/20270101 ./parallelNruns.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 8
```

```bash
sbatch --export=ALL,CCP4_MODULE=ccp4/9.1.000 cumulativeNruns.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 8
```

Set any of the three variables to an empty string to skip that module and
take its programs from your `PATH`. A job stops with an error when a module
cannot be loaded. List the installed versions with `module avail XDS`,
`module avail durin`, and `module avail ccp4`. To use CCP4 programs from a directory that is not a
module, name the directory in `CCP4_BIN`, and the scripts add it to the
`PATH`.

### The helper scripts

All of the scripts take `autoxds.sh`, `multiscale.sh`, and
`solve_structure_lite` from the folder in `AUTOXDS_HOME`. The default is
`~/software/autoxds4sooner`. To use a shared copy, name its folder once.

```bash
export AUTOXDS_HOME=/path/to/shared/autoxds4sooner
```

### On a Mac

The scripts detect macOS. They then load no modules, take CCP4 from
`/Applications/ccp4-9.0/ccp4-9/bin`, and take the helper scripts from
`~/software/autoxds4mac`. With the `mac` folder on your `PATH`, a stand-in
for `sbatch` runs the jobs on the Mac, so the commands in this README work
without SLURM.

```bash
export PATH="$HOME/autoxds-slurm/mac:$PATH"
./parallelNruns.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 8
```

[docs/macos.md](docs/macos.md) has the setup and the details. Do not put the
`mac` folder on your `PATH` on a cluster.

### Memory requests

Request less memory than the node holds. A node with 32 GB of RAM offers
about 31 GB to jobs, so a request for `32G` is rejected and a request for
`28G` is accepted.

## Tutorial

The tutorial uses one example throughout. The crystal is cubic with a unit
cell of 114.10, 114.10, 114.10, 90.00, 90.00, 90.00. The space group number
198 (P 2(1) 3) is a placeholder, so replace it with the space group of your
crystal. The images are in `/path/to/xtal`, the stem is `xtal`, and each run
has 1800 images.

The flowcharts use these symbols.

| Symbol                     | Meaning                                    |
|:---------------------------|:-------------------------------------------|
| Oval                       | Start or end                               |
| Rectangle with side bars   | External program (`autoxds`, `multiscale`) |
| Plain rectangle            | Step inside the script                     |
| Diamond                    | Decision                                   |
| Trapezoid pair             | Start and end of a loop                    |
| Thick bar pair             | Start and end of parallel paths            |

### 1. Process one run

Start with one run to confirm that the cell, the space group, and the
resolution limit are sensible. The scripts in `examples` each call `autoxds`
once on one run.

![Flowchart for one run](img/oneRun_flowchart.png)

Each example comes in two forms. In the plain form you edit the settings at
the top of the file. In the form whose name ends in `CL`, you give the
settings on the command line.

To use the plain form, copy `examples/oneRun.sh`, edit the settings, and
submit it.

```bash
cp examples/oneRun.sh .
sbatch oneRun.sh
```

The settings are at the top of the file.

```bash
STEM=xtal                                      # image file name before the run number
RUN=1                                          # run number
HIGHRES=1.50                                   # high-resolution limit in Angstroms
SYMM=198                                       # space group number
CELL="114.10 114.10 114.10 90.00 90.00 90.00"  # unit cell
IMAGEDIR=/path/to/xtal                         # directory that holds the images
LAST=""                                        # last image to process, or empty for all
```

The command-line form needs no editing. Its arguments are in the same order
as those of the multi-run scripts, with the run number last.

```bash
sbatch examples/oneRunCL.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1
```

Both forms load the XDS, Durin, and CCP4 modules and then make this call.

```bash
"$AUTOXDS" xtal_1_00001.cbf -highres 1.50 -symm 198 \
  -cell 114.10 114.10 114.10 90.00 90.00 90.00 -friedel true
```

The option `-friedel true` states that Friedel's law holds, so the Bijvoet
pairs are merged. By default `autoxds` processes every image of the run. Set
`LAST` to stop at an earlier image.

```bash
sbatch --export=ALL,LAST=900 examples/oneRunCL.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1
```

Follow the job and then inspect the result.

```bash
squeue --me
seff <jobid>
ls /path/to/xtal/xtal_1_xds
```

The output directory `xtal_1_xds` holds the XDS log files, the unmerged
reflections in `xtal_1_xds.mtz`, and the scaled data in `xtal_1_aimless.mtz`
with the statistics in `xtal_1_aimless.log`. The `seff` command reports the
peak memory and the elapsed time. Use these two numbers to set the memory and
time requests for the multi-run jobs. The job ends with a failed status when
indexing, integration, or scaling fails.

#### Start from the first image alone

For a new crystal you may not know the space group, the cell, or the
resolution limit. `examples/oneRunImageOnly.sh` takes the name of the first
image as its only argument.

```bash
sbatch examples/oneRunImageOnly.sh /path/to/xtal/xtal_1_00001.cbf
```

It loads the same modules and then makes this call in the directory of the
image.

```bash
"$AUTOXDS" xtal_1_00001.cbf
```

No option is passed, so `autoxds` and XDS choose the space group, the cell,
and the resolution limit. The image name may be an absolute path or a path
relative to the directory from which you submit the job. The output goes to
`xtal_1_xds` beside the images, as above. Read the space group and the cell
from the log files, and then repeat the run with `oneRunCL.sh` when you want
to set them yourself. `LAST` works as it does for the other scripts.

### 2. Process one run of SAD data

In a SAD experiment the signal is the small difference between the two
members of each Bijvoet pair. Merging the pairs would average the signal
away, so the pairs must be kept separate. The only change from the first
example is `-friedel false`.

```bash
cp examples/oneRunSAD.sh .
sbatch oneRunSAD.sh
```

```bash
sbatch examples/oneRunSADCL.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1
```

Both forms make this call.

```bash
"$AUTOXDS" xtal_1_00001.cbf -highres 1.50 -symm 198 \
  -cell 114.10 114.10 114.10 90.00 90.00 90.00 -friedel false
```

With `-friedel false`, `autoxds` sets `FRIEDEL'S_LAW=FALSE` in XDS and turns
on the anomalous option in AIMLESS. The log file `xtal_1_aimless.log` then
reports the anomalous statistics, which show how far the anomalous signal
extends in resolution.

The flowchart is the same as for the first example.

Both multi-run scripts take the same choice through the `FRIEDEL` setting.
The default is `true`. Set it to `false` to keep the Bijvoet pairs separate
in every run and in every merge.

```bash
sbatch --export=ALL,FRIEDEL=false cumulativeNruns.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 8
```

```bash
FRIEDEL=false ./parallelNruns.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 8
```

Each job prints the value of `FRIEDEL` near the top of its log, so you can
confirm how a data set was processed. The value is not case sensitive, and
any value other than `true` or `false` stops the script with a usage error.

### 3. Go from SAD data to a structure

`examples/oneRunSAD2structure.sh` processes one run of SAD data and then
tries to solve the structure. It works in two steps.

1. `autoxds` processes the run with `-friedel false`.
2. The SSRL script `solve_structure_lite` runs SHELXC, SHELXD, and SHELXE on
   the result. SHELXD looks for the anomalous scatterers, and SHELXE traces a
   polyalanine model in both hands.

The second step needs three more settings.

| Setting    | Meaning                                    | Example |
|:-----------|:-------------------------------------------|:--------|
| `anomatom` | Symbol of the anomalous scatterer          | `Se`    |
| `natom`    | Number of anomalous scatterers to find     | `8`     |
| `ntry`     | Number of SHELXD tries (optional)          | `50`    |

In the plain form, edit `ANOMATOM`, `NATOM`, and `NTRY` with the other
settings at the top of the file.

```bash
cp examples/oneRunSAD2structure.sh .
sbatch oneRunSAD2structure.sh
```

In the command-line form, they follow the run number. The number of tries is
optional and defaults to 50.

```bash
sbatch examples/oneRunSAD2structureCL.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1 Se 8
```

The results of the second step are written into `xtal_1_xds`.

| File                                         | Content                              |
|:---------------------------------------------|:-------------------------------------|
| `xtal_1_fa.pdb`                              | Heavy atom sites from SHELXD         |
| `xtal_1.pdb` and `xtal_1_i.pdb`              | Traced models for the two hands      |
| `xtal_1_shelxe.log` and `xtal_1_shelxe_i.log` | SHELXE logs for the two hands       |
| `xtal_1_shelxc.log` and `xtal_1_shelxd.log`  | SHELXC and SHELXD logs               |

The job log reports the pseudo-free CC of each hand. The hand with the
clearly higher value is the correct one. The job ends with a failed status
when `autoxds` fails or when SHELXD writes no sites, and the structure
solution is skipped when the first step fails.

The SHELX programs come with the CCP4 module, so nothing more is needed on
Sooner. To use other copies, name their directory in `SHELX_BIN`.

```bash
sbatch --export=ALL,SHELX_BIN=/path/to/shelx examples/oneRunSAD2structureCL.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1 Se 8
```

Structure solution takes much longer than data processing. Raise `--time` on
the `sbatch` command line if the job reaches its limit of 4 hours.

### 4. Find the high-resolution limit

The first three examples used a limit of 1.50 A without asking whether it is
right. Find the limit by processing one run with several limits and comparing
the outer shells. `oneRunDminFind.sh` does this as a job array.

![Flowchart of oneRunDminFind.sh](img/oneRunDminFind_flowchart.png)

Give the script the two ends of the search and either the number of
increments or the size of each increment in Angstroms. A whole number is a
count, and a number with a decimal point is a size. These two commands both
test 2.00, 1.90, 1.80, 1.70, 1.60, and 1.50 A.

```bash
./oneRunDminFind.sh xtal 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1 2.00 1.50 5
```

```bash
./oneRunDminFind.sh xtal 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1 2.00 1.50 0.10
```

Run the script on a login node. It submits one `autoxds` task per limit and
a summary job that waits for all of them. The results go to
`xtal_1_dminFind` in the image directory, and the summary job writes one
line per test to `dminFind_summary.txt`.

```text
Dmin(A)   Status      Rmeas   I/sd(I)   CC(1/2)  Compl(%)      Mult  AimlessEst
2.00      ok          0.412       5.8     0.932      99.8       6.5       2.00A
1.80      ok          0.790       2.8     0.791      99.7       6.5       1.80A
1.60      ok          1.920       0.9     0.341      98.9       6.4       1.60A
1.50      ok          3.310       0.4     0.118      97.2       6.3       1.57A

Suggested limit: 1.60 A. This is the highest resolution tested
whose outer shell has a CC(1/2) of at least 0.30.
```

The numbers in this table are invented to show the layout. The suggestion
uses CC(1/2) alone, so read the other columns before you accept it.

#### Choose the limit with your own criteria

The suggestion above rests on a CC(1/2) of 0.30, which is one convention
among several. Other crystallographers require a mean I/sigma(I) of 1.5 or
2.0 in the outer shell, alone or together with CC(1/2). `oneRunDminSelect.sh`
applies the criteria that you state to the results of the search, and it
selects the test that meets all of them at the highest resolution.

```text
sbatch oneRunDminSelect.sh folder model criteria
```

Give it the folder that `oneRunDminFind.sh` wrote, the name of an Ollama
model, and your criteria in plain English.

```bash
sbatch oneRunDminSelect.sh /path/to/xtal/xtal_1_dminFind llama3.1:8b 'CC half at least 0.3 and I over sigma at least 1.5'
```

The job loads the Ollama module, starts a private Ollama server on the node,
and runs the `dmin-select` skill in `skills/dmin-select`. The work is divided
so that the model cannot change a number.

| Step                                             | Done by                         |
|:-------------------------------------------------|:--------------------------------|
| Turn your words into structured criteria         | The model                       |
| Check that the criteria are valid, and print them | The program `dmin_select.py`   |
| Read the tables, compare, and select             | The program `dmin_select.py`    |
| Write a short commentary                         | The model                       |
| Discard a commentary with a number that is not in the data | The program `dmin_select.py` |

The report is written to `dminSelect_report.txt` in the folder.

```text
Criteria (interpreted by the model llama3.1:8b from: CC half at least 0.3 and I over sigma at least 1.5):
  1. CC(1/2) >= 0.3 in the outer shell
  2. I/sd(I) >= 1.5 in the outer shell

Test(A)  Dmin(A)  Status   CC(1/2)  I/sd(I)    Rmeas  Compl(%)    Mult  Criteria
2.00     2.00     ok         0.932      5.8    0.412      99.8     6.5  all met
1.80     1.80     ok         0.791      2.8    0.790      99.7     6.5  all met
1.70     1.70     ok         0.612      1.7    1.184      99.5     6.4  all met
1.60     1.60     ok         0.341      0.9    1.920      98.9     6.4  fails I/sd(I)
1.50     1.50     ok         0.118      0.4    3.310      97.2     6.3  fails CC(1/2), I/sd(I)

Result: 1.70 A. This is the highest resolution tested that meets every criterion.
```

The numbers in this report are invented to show the layout. Always read the
first lines of the report, which state the criteria as they were applied. If
the model misread your words, restate them or use the structured form.

The structured form needs no model, no Ollama, and no job. Run the program
directly on a login node.

```bash
python3 skills/dmin-select/dmin_select.py /path/to/xtal/xtal_1_dminFind --criteria 'cc_half >= 0.30, i_over_sigma >= 1.5'
```

| Statistic       | Meaning                       | Example                  |
|:----------------|:------------------------------|:-------------------------|
| `cc_half`       | CC(1/2)                       | `cc_half >= 0.30`        |
| `i_over_sigma`  | Mean I/sigma(I)               | `i_over_sigma >= 2.0`    |
| `completeness`  | Completeness in percent       | `completeness >= 95`     |
| `multiplicity`  | Multiplicity                  | `multiplicity >= 3`      |
| `rmeas`, `rpim`, `rmerge` | R factors           | `rpim <= 0.5`            |

Each criterion refers to the outer shell unless you add `(overall)` or
`(inner)`. When no test meets every criterion, no limit is selected. The
report then names the test that misses by the least, and the job ends with a
failed status.

The model must already be installed where Ollama looks for models. The job
lists the installed models when the one you asked for is missing.

#### Search by hand

You can also search by hand, one limit at a time, with
`examples/oneRunCL.sh` and the `summary-rename-dir` function from
[aimless-summary-table-extraction](https://github.com/MooersLab/aimless-summary-table-extraction).

```bash
cd /path/to/xtal
sbatch --wait ~/autoxds-slurm/examples/oneRunCL.sh xtal 1.80 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1
summary-rename-dir xtal 1 1.80A
```

[docs/resolution-limit.md](docs/resolution-limit.md) covers the search, the
selection, and the search by hand in full, with the guides for judging the
outer shell.

### 5. Merge after each run with cumulativeNruns.sh

Use `cumulativeNruns.sh` when you want to know how the merged data improve
as runs are added. This is useful for finding the point at which radiation
damage outweighs the gain in multiplicity. The script processes the runs one
after another. After each run from run 2 onward, it merges all of the runs
processed so far.

![Flowchart of the loop in cumulativeNruns.sh](img/cumulativeNruns_flowchart.png)

The trapezoids mark the loop. Everything between them repeats once per run,
and the dashed arrow returns to the start of the loop until the last run is
done. Run 1 skips the merge because there is nothing to merge it with.

Submit the job for eight runs.

```bash
sbatch cumulativeNruns.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 8
```

The job writes one merge directory after each run.

| After run | Merge directory | Runs merged |
|:----------|:----------------|:------------|
| 2         | `one2`          | 1 to 2      |
| 3         | `one23`         | 1 to 3      |
| 4         | `one234`        | 1 to 4      |
| 8         | `one2345678`    | 1 to 8      |

From run 18 onward the names shorten to `one1718`, `one171819`, and so on.
These later merges still include runs 1 to 17. The names follow the script
that was used at the beamline.

Compare the statistics across the series.

```bash
grep -A 30 "Summary data for" /path/to/xtal/one*/merge_aimless.log
```

The serial job can take many hours, because each run waits for the one
before it and each merge is larger than the last. Section 7 describes a
faster way to get the same series with `parallelNruns.sh`. If the job reaches its time
limit, restart it at the first unfinished run.

```bash
sbatch --export=ALL,START=5 cumulativeNruns.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 8
```

The job log is `cumulativeNruns_<jobid>.out`, and the error log is
`cumulativeNruns_<jobid>.err`.

### 6. Process all runs at once with parallelNruns.sh

Use `parallelNruns.sh` when you need only the final merged data set. This is
the faster route. The script submits a job array with one task per run, so
the runs are processed at the same time on separate nodes. It also submits a
merge job that SLURM holds until every task of the array has ended. Section 7
shows how to get a series of merges from the same script.

![Flowchart of parallelNruns.sh](img/parallelNruns_flowchart.png)

The two thick bars enclose the parallel paths. The dotted line and the
ellipsis stand for the runs between run 2 and run N. The arrow that leaves
the second bar is followed only when all of the runs have finished.

Run the script on a login node. Do not submit it with `sbatch`.

```bash
./parallelNruns.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 8
```

The script prints the two job numbers and returns at once.

```text
Submitted autoxds job array 36610001 (tasks 1-8) to 32gb_20core
Submitted multiscale job array 36610002, held until array 36610001 has finished
Merges after runs: 8
FRIEDEL=true
Final merged output will be in /path/to/xtal/runs1to8
Check progress with: squeue --me
```

You can log out while the jobs run. The merged data are written to
`runs1to8`. Each array task writes `parallelNruns_xtal_<jobid>_<run>.out`,
and the merge job writes `parallelNruns_xtal_merge_<jobid>_<last run>.out`.

Each task asks for a whole node. On a busy cluster, limit the
number of tasks that run at once so that the array does not wait for many
free nodes.

```bash
MAXPAR=4 ./parallelNruns.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 8
```

### 7. Merge after every Y runs with parallelNruns.sh

You can have the merge series and the speed of the job array together. Set
`MERGE_EVERY=Y` to merge runs 1 to Y, runs 1 to 2Y, and so on, up to the
final merge of all N runs.

![Flowchart of parallelNruns.sh with MERGE_EVERY](img/parallelNruns_mergeEvery_flowchart.png)

The first pair of bars encloses the runs, as before. The second pair encloses
the merges. Each merge is a separate task that screens its own runs and then
calls `multiscale`, so the merges also run at the same time.

Merge after every fourth run of 32 runs.

```bash
MERGE_EVERY=4 ./parallelNruns.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 32
```

The script reports the merge points.

```text
Merges after runs: 4 8 12 16 20 24 28 32
```

| Merge directory | Runs merged |
|:----------------|:------------|
| `runs1to4`      | 1 to 4      |
| `runs1to8`      | 1 to 8      |
| `runs1to12`     | 1 to 12     |
| `runs1to32`     | 1 to 32     |

The final merge of all N runs is always included, even when N is not a
multiple of Y. With `MERGE_EVERY=1` you get the same series as
`cumulativeNruns.sh`, with one merge after each run from run 2 onward.

The serial script repeats the work of every earlier merge before it starts
the next one. Here the merges do not wait for one another. The whole series
takes about as long as the largest merge, provided that enough nodes are
free. Set `MERGE_MAXPAR` to limit the number of merges that run at once.

#### How long the merges take

The time for one merge grows as the square of the number of runs in it. The
table shows the times from one crystal with 10 runs of 1800 images, measured
on a beamline server. Each run took about 3 minutes in `autoxds`, whatever
its position in the series.

| Runs merged | Merge time (minutes) |
|:------------|:---------------------|
| 2           | 2                    |
| 4           | 8                    |
| 6           | 16                   |
| 8           | 30                   |
| 10          | 52                   |

These times follow 0.52 k^2 minutes for a merge of k runs. The total for a
serial series is the sum of all of the merges, so it grows as the cube of the
number of runs. The estimates below extend the fit to more runs. They are
extrapolations for that crystal and that server, so treat them as a guide.

| Runs | Final merge alone | Whole serial series | Parallel series with `MERGE_EVERY=1` |
|:-----|:------------------|:--------------------|:-------------------------------------|
| 10   | 52 minutes        | 3.1 hours           | about 1 hour                         |
| 15   | about 2 hours     | about 11 hours      | about 2 hours                        |
| 32   | about 9 hours     | about 4 days        | about 9 hours                        |

Three practical points follow.

- The merges dominate the total time, and `autoxds` does not.
- The default time limit of a merge job is 24 hours for this reason. Lower
  `MERGE_TIME` for a small set if you want the job to start sooner in a busy
  queue.
- For a serial job with many runs, set `--time` well above the estimate, and
  remember that `START` lets you resume.

The directory names differ between the two scripts. `cumulativeNruns.sh`
writes `one2`, `one23`, and so on, and `parallelNruns.sh` writes `runs1to2`,
`runs1to3`, and so on.

### 8. Read the screening report

Both scripts screen the runs before every merge. A run is left out in two
cases.

1. The run has no `<stem>_<run>_xds/<stem>_<run>_xds.mtz` file. `autoxds`
   does not write this file when indexing, integration, or scaling fails.
2. The space group of the run differs from the reference. The reference is
   the most common space group among the runs, and a tie goes to the space
   group on the command line.

The report is printed in the job log and saved as `runs_screened.txt` in the
merge directory.

```text
Screening of runs 1 to 8 for runs1to8:
  run 1: used, space group 198
  run 2: used, space group 198
  run 3: OMITTED, no xtal_3_xds/xtal_3_xds.mtz (indexing, integration, or scaling failed)
  run 4: used, space group 198
  run 5: OMITTED, space group 195 differs from the reference 198
  run 6: used, space group 198
  run 7: used, space group 198
  run 8: used, space group 198
  accepted 6 of 8 runs, reference space group 198
```

The merge is still written when runs are omitted, but the job ends with a
failed status so that `sacct` draws your attention to it. Look in
`xtal_3_xds/IDXREF.LP` to learn why run 3 failed to index.

### 9. Troubleshoot

| Symptom                                               | Cause and remedy                                                                              |
|:------------------------------------------------------|:----------------------------------------------------------------------------------------------|
| `Memory required by task is not available`            | The request exceeds what the node offers. Lower `--mem` or `MEM`.                             |
| `invalid partition specified`                         | List the partitions with `sinfo -s` and set `--partition` or `PARTITION`.                     |
| `first image ... not found`                           | The image names do not match `<stem>_<run>_00001.cbf`, or `imagedir` is wrong.                |
| The job does not appear in the queue                  | Run `sacct -u $USER -X --starttime today` to see whether it ran and ended at once.            |
| `fewer than two accepted runs`                        | Most runs failed. Process one run by itself and read its log files.                           |
| `module load ... failed`                              | The module is not installed under that name. Run `module avail` with `XDS`, `durin`, or `ccp4`, and set `XDS_MODULE`, `DURIN_MODULE`, or `CCP4_MODULE`. |
| `the module command was not found`                    | The job could not find the module system. Put XDS and CCP4 on your `PATH`, and set the three module variables to empty strings. |
| `cannot find shelxc shelxd shelxe`                    | They come with the CCP4 module. Check `CCP4_MODULE`, or set `SHELX_BIN` to their directory.  |
| `the model ... is not installed`                      | Ollama has no copy of that model. Choose one from the list that the job prints, or download the model first. |
| `could not turn the criteria into the structured form` | The model did not understand your criteria. Restate them, or write them as `cc_half >= 0.30, i_over_sigma >= 1.5`. |
| `The commentary of the model was discarded`           | The model wrote a number that is not in the data. The selection is unaffected.               |
| `FRIEDEL must be true or false`                       | The `FRIEDEL` setting has another value. Set it to `true` or `false`.                         |
| `run this script directly ... not with sbatch`        | `parallelNruns.sh` was submitted with `sbatch`. Run it on a login node.                       |

## Tests

The test suite checks the logic of every script without SLURM, XDS, CCP4, or
SHELX. Small stand-in programs replace `sbatch`, `module`, `autoxds`,
`multiscale`, `mtzdmp`, `solve_structure_lite`, the SHELX programs, the
Ollama server, and `uname`, so the tests run in well under a minute on a laptop or a login
node. The tests need Python 3.

```bash
bash tests/run_tests.sh
```

Add `-v` to show the output and the recorded calls of any test that fails.

```bash
bash tests/run_tests.sh -v
```

The last line reports the totals, and the exit status is 0 only when every
test passes.

```text
317 passed, 0 failed
```

The tests cover these behaviors.

| Area                | What is checked                                                                    |
|:--------------------|:-----------------------------------------------------------------------------------|
| Arguments           | Wrong argument counts, a number of runs that is not an integer, a missing directory |
| Calls to `autoxds`  | One call per run, with the cell passed as six words                                |
| Merge series        | No merge after run 1, and the merge directory names up to and beyond run 17        |
| Screening           | Omission of failed runs and of runs with a deviant space group, and the tie rule   |
| `FRIEDEL` setting   | The default, the value `false` in both scripts, and the rejection of other values  |
| Job submission      | The array specification, the `MAXPAR` limit, and the dependency of the merge job   |
| `MERGE_EVERY` setting | The merge points, the final merge, the directory names, and the rejection of bad values |
| XDS, Durin, and CCP4 modules | The default modules and their order, other versions, empty values, and a module that fails to load |
| Single-run scripts  | Syntax of all seven, the `autoxds` call, `LAST`, `-friedel false` for SAD, the call with the image name alone, and the bad-argument checks |
| Structure solution  | The call to `solve_structure_lite`, the optional number of tries, and the skip when `autoxds` fails |
| Resolution search   | The lists of limits for a count and for a size, the directory and file names, the table, and the suggested limit |
| Selection of the limit | The rule for CC(1/2), I/sigma, and combined criteria, the spellings that are understood, failed tests, and the case where no test passes |
| Language model      | Interpretation of plain English, rejection of invalid replies, and the discarding of a commentary with an invented number |
| Selection job       | The Ollama module, the private server and its shutdown, a missing model, and the joining of split arguments |
| Stand-in for `sbatch` | Arrays, the tasks at once, the log file names, `--export`, `--wait`, the refusal beside a real SLURM, and three scripts run from start to end |
| Defaults by computer | The helpers and modules on a Mac and on Sooner, and `AUTOXDS_HOME`                |
| Exit codes          | Status 0 for success, 1 for a problem during processing, 2 for a usage error       |

The table parsing in `oneRunDminFind.sh` was checked against the summary
table of a real AIMLESS log. The tests do not process real images. Before you trust a new installation,
process one run as in the first tutorial example and compare the statistics
with those from the beamline.

## Documentation

- This README holds the installation steps and the tutorial.
- [docs/reference.md](docs/reference.md) is the reference for all of the
  scripts. It lists every argument, environment variable, output file, and
  exit code, and it states the screening rules in full.
- [docs/resolution-limit.md](docs/resolution-limit.md) shows how to find the
  high-resolution limit, first by iterating with `oneRunCL.sh` and
  `summary-rename-dir`, then with `oneRunDminFind.sh`, and how to choose the
  limit with your own criteria with `oneRunDminSelect.sh`.
- [docs/macos.md](docs/macos.md) shows how to run the scripts on a Mac with
  autoxds4mac and without SLURM.
- [skills/dmin-select/SKILL.md](skills/dmin-select/SKILL.md) is the skill
  that the language model follows. It states how criteria are interpreted and
  how the selection is made.
- The comment block at the top of each script summarizes its usage.
- The flowcharts are drawn by the Python scripts in `img`. Redraw them after
  a change with the following commands.

```bash
pip install graphviz
cd img
python oneRun_flowchart.py -f png --dpi 100
python oneRunDminFind_flowchart.py -f png --dpi 100
python cumulativeNruns_flowchart.py -f png --dpi 100
python parallelNruns_flowchart.py -f png --dpi 100
python parallelNruns_flowchart.py --merge-every -f png --dpi 100
```

Each flowchart script also accepts `-f pdf` for a vector copy and
`--vertical` for a top-to-bottom layout.

## Acknowledgments

- The `autoxds` and `multiscale` scripts were written at the Stanford
  Synchrotron Radiation Lightsource (SSRL).
- [XDS](https://xds.mr.mpg.de/) integrates and scales the diffraction
  images.
- [CCP4](https://www.ccp4.ac.uk/) supplies POINTLESS, AIMLESS, TRUNCATE, and
  MTZDMP.
- The computing was performed at the OU Supercomputing Center for Education
  and Research (OSCER) at the University of Oklahoma.

## Contributing

Contributions are welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md)
for guidelines on how to submit issues, feature requests, and pull requests.

## License

This project is licensed under the MIT License. See the [LICENSE](LICENSE)
file for details.

## Update table

| Version | Changes                                                      | Date              |
|:---------|:--------------------------------------------------------------|:-------------------|
| 0.1.0   | Initiate project. Added badges, funding, and this update table. | 2026 December 03 |
| 0.2.0   | Added the FRIEDEL setting to both scripts. Renamed the serial script to cumulativeNruns.sh. Added LICENSE and CONTRIBUTING.md. | 2026 December 03 |
| 0.3.0   | Added the MERGE_EVERY setting to parallelNruns.sh for a merge after every Y runs. | 2026 December 03 |
| 0.3.1   | Raised the default MERGE_TIME to 24 hours. Documented the growth of the merge time with the number of runs. | 2026 December 03 |
| 0.4.0   | XDS is loaded with module load XDS/20260616. Added oneRunDminFind.sh, the structure-solution example, the command-line variants of the single-run examples, and docs/resolution-limit.md. Renamed the example job files from .sbatch to .sh. | 2026 December 03 |
| 0.4.1   | CCP4 is loaded with module load ccp4/9.0.005, which also supplies the SHELX programs. Added CCP4_MODULE. | 2026 December 03 |
| 0.4.2   | Durin is loaded with module load durin/2026.08-GCCcore-14.3.0. Added DURIN_MODULE. | 2026 December 03 |
| 0.5.0   | Added the dmin-select skill and oneRunDminSelect.sh, which choose the resolution limit from a search with the criteria of the user, read by a local model through Ollama. | 2026 December 03 |
| 0.6.0   | Added mac/sbatch, a stand-in for sbatch on a computer without SLURM, defaults for macOS with autoxds4mac, the AUTOXDS_HOME setting, and docs/macos.md. Fixed the default path of the helper scripts in cumulativeNruns.sh. | 2026 December 03 |
| 0.7.0   | Added examples/oneRunImageOnly.sh, which processes one run from the name of the first image alone. | 2026 December 04 |

## Sources of funding

- NIH: R01 CA242845
- NIH: R01 AI088011
- NIH: P30 CA225520 (PI: R. Mannel)
- NIH: P20 GM103640 and P30 GM145423 (PI: A. West)
