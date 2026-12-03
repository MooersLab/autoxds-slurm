![Version](https://img.shields.io/static/v1?label=autoxds-slurm&message=0.3.1&color=brightcolor)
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
processing that are not available at SSRL.

## Features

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
- Test the logic of the scripts on a laptop without SLURM, XDS, or CCP4.

## Prerequisites

- Bash 4.0 or later.
- A SLURM cluster (`sbatch`, `squeue`, `sacct`, and `seff`).
- [XDS](https://xds.mr.mpg.de/) (`xds_par` and `xscale_par`).
- [CCP4](https://www.ccp4.ac.uk/) (`pointless`, `aimless`, `truncate`, and
  `mtzdmp`).
- The bash ports of the SSRL scripts `autoxds.sh` and `multiscale.sh`. The
  scripts expect them in `~/software/autoxds4sooner`.
- Diffraction images named `<stem>_<run>_<image number>.cbf`, for example
  `xtal_1_00001.cbf` for the first image of run 1.
- Python 3 with the `graphviz` package and the Graphviz program `dot`. These
  are needed only to redraw the flowcharts.

## Installation

Clone the repository on the cluster and make the scripts executable.

```bash
git clone https://github.com/MooersLab/autoxds-slurm.git
cd autoxds-slurm
chmod +x cumulativeNruns.sh parallelNruns.sh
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
| `AUTOXDS`         | Path to `autoxds.sh`                           | `~/software/autoxds4sooner/autoxds.sh`     |
| `MULTISCALE`      | Path to `multiscale.sh`                        | `~/software/autoxds4sooner/multiscale.sh`  |

`cumulativeNruns.sh` takes its SLURM settings from the `#SBATCH` lines at
the top of the file. Override them on the `sbatch` command line.

```bash
sbatch --partition=mooerslab --cpus-per-task=24 --mem=30G --time=3-00:00:00 \
  cumulativeNruns.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 8
```

It also reads `START`, `FRIEDEL`, `NIMAGES`, `AUTOXDS`, and `MULTISCALE` from
the environment. Pass them with `--export`.

```bash
sbatch --export=ALL,START=5 cumulativeNruns.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 8
```

Both scripts pass the value of `NIMAGES` to `autoxds` with `-end`. The
current `autoxds` has no `-end` option and ignores it, so every image of each
run is processed whatever the value of `NIMAGES`.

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
resolution limit are sensible. One run needs no script from this repository.
A short SLURM job file calls `autoxds` directly.

![Flowchart for one run](img/oneRun_flowchart.png)

Copy `examples/oneRun.sbatch`, edit the image directory and the first image
name, and submit it.

```bash
cp examples/oneRun.sbatch .
sbatch oneRun.sbatch
```

The job file ends with this call.

```bash
"$AUTOXDS" xtal_1_00001.cbf -highres 1.50 -symm 198 \
  -cell 114.10 114.10 114.10 90.00 90.00 90.00 -friedel true
```

The cell is not in quotation marks here because `autoxds` reads the six
numbers as six separate words. The option `-friedel true` states that
Friedel's law holds, so the Bijvoet pairs are merged.

By default `autoxds` processes every image of the run. Add `-last N` to stop
at image N.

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
time requests for the multi-run jobs.

### 2. Process one run of SAD data

In a SAD experiment the signal is the small difference between the two
members of each Bijvoet pair. Merging the pairs would average the signal
away, so the pairs must be kept separate. The only change from the first
example is `-friedel false`.

```bash
cp examples/oneRunSAD.sbatch .
sbatch oneRunSAD.sbatch
```

The job file ends with this call.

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

### 3. Merge after each run with cumulativeNruns.sh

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
before it and each merge is larger than the last. Section 5 describes a
faster way to get the same series with `parallelNruns.sh`. If the job reaches its time
limit, restart it at the first unfinished run.

```bash
sbatch --export=ALL,START=5 cumulativeNruns.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 8
```

The job log is `cumulativeNruns_<jobid>.out`, and the error log is
`cumulativeNruns_<jobid>.err`.

### 4. Process all runs at once with parallelNruns.sh

Use `parallelNruns.sh` when you need only the final merged data set. This is
the faster route. The script submits a job array with one task per run, so
the runs are processed at the same time on separate nodes. It also submits a
merge job that SLURM holds until every task of the array has ended. Section 5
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

### 5. Merge after every Y runs with parallelNruns.sh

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

### 6. Read the screening report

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

### 7. Troubleshoot

| Symptom                                               | Cause and remedy                                                                              |
|:------------------------------------------------------|:----------------------------------------------------------------------------------------------|
| `Memory required by task is not available`            | The request exceeds what the node offers. Lower `--mem` or `MEM`.                             |
| `invalid partition specified`                         | List the partitions with `sinfo -s` and set `--partition` or `PARTITION`.                     |
| `first image ... not found`                           | The image names do not match `<stem>_<run>_00001.cbf`, or `imagedir` is wrong.                |
| The job does not appear in the queue                  | Run `sacct -u $USER -X --starttime today` to see whether it ran and ended at once.            |
| `fewer than two accepted runs`                        | Most runs failed. Process one run by itself and read its log files.                           |
| `FRIEDEL must be true or false`                       | The `FRIEDEL` setting has another value. Set it to `true` or `false`.                         |
| `run this script directly ... not with sbatch`        | `parallelNruns.sh` was submitted with `sbatch`. Run it on a login node.                       |

## Tests

The test suite checks the logic of both scripts without SLURM, XDS, or CCP4.
Small stand-in programs replace `sbatch`, `autoxds`, `multiscale`, and
`mtzdmp`, so the tests run in a few seconds on a laptop or a login node.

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
65 passed, 0 failed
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
| Exit codes          | Status 0 for success, 1 for a problem during processing, 2 for a usage error       |

The tests do not process real images. Before you trust a new installation,
process one run as in the first tutorial example and compare the statistics
with those from the beamline.

## Documentation

- This README holds the installation steps and the tutorial.
- [docs/reference.md](docs/reference.md) is the reference for both scripts.
  It lists every argument, environment variable, output file, and exit code,
  and it states the screening rules in full.
- The comment block at the top of each script summarizes its usage.
- The flowcharts are drawn by the Python scripts in `img`. Redraw them after
  a change with the following commands.

```bash
pip install graphviz
cd img
python oneRun_flowchart.py -f png --dpi 100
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

## Sources of funding

- NIH: R01 CA242845
- NIH: R01 AI088011
- NIH: P30 CA225520 (PI: R. Mannel)
- NIH: P20 GM103640 and P30 GM145423 (PI: A. West)
