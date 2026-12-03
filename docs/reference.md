# Reference for autoxds-slurm

This page documents the two scripts in full. See the
[README](../README.md) for the installation steps and the tutorial.

## Arguments shared by both scripts

```text
stem  highres  symm  cell  imagedir  nruns
```

| Position | Name       | Description                                                                 |
|:---------|:-----------|:----------------------------------------------------------------------------|
| 1        | `stem`     | Image file name before the run number. The first image of run 3 is `<stem>_3_00001.cbf`. |
| 2        | `highres`  | High-resolution limit in Angstroms, passed to `autoxds -highres`.           |
| 3        | `symm`     | Space group number, passed to `autoxds -symm`.                              |
| 4        | `cell`     | Six cell parameters in one pair of quotation marks, passed to `autoxds -cell`. |
| 5        | `imagedir` | Directory that holds the images. Output is written here.                    |
| 6        | `nruns`    | Number of runs, a positive integer. Runs are numbered from 1.               |

Keep the path to `imagedir` free of spaces.

## cumulativeNruns.sh

### Synopsis

```bash
sbatch cumulativeNruns.sh stem highres symm cell imagedir nruns
```

### Behavior

1. Checks the arguments and changes to `imagedir`.
2. For each run from `START` to `nruns`, runs `autoxds` on the run.
3. After each run from run 2 onward, screens runs 1 to the current run and
   merges the accepted runs with `multiscale`.
4. Exits with status 1 if any run had a problem.

A failed run does not stop the job. The loop continues with the next run.

### SLURM settings

The settings are the `#SBATCH` lines at the top of the file. Any of them can
be overridden on the `sbatch` command line.

| Setting             | Value in the file |
|:--------------------|:------------------|
| `--partition`       | `32gb_20core`     |
| `--cpus-per-task`   | `20`              |
| `--mem`             | `28G`             |
| `--time`            | `24:00:00`        |
| `--job-name`        | `cumulativeNruns` |
| `--output`          | `cumulativeNruns_%j.out` |
| `--error`           | `cumulativeNruns_%j.err` |

### Environment variables

Pass these with `sbatch --export=ALL,NAME=value`.

| Variable     | Description                                   | Default                                    |
|:-------------|:----------------------------------------------|:-------------------------------------------|
| `START`      | First run to process, for resuming a job      | `1`                                        |
| `FRIEDEL`    | `true` merges the Bijvoet pairs, `false` keeps them separate | `true`                      |
| `NIMAGES`    | Value passed to `autoxds` with `-end` (see the limitations) | `1800`                       |
| `AUTOXDS`    | Path to `autoxds.sh`                          | `~/software/autoxds4sooner/autoxds.sh`     |
| `MULTISCALE` | Path to `multiscale.sh`                       | `~/software/autoxds4sooner/multiscale.sh`  |

When a job is resumed with `START`, the merges still screen the runs from
run 1, so the runs from the earlier job are included.

### Merge directory names

| Run     | Merge directory                         |
|:--------|:----------------------------------------|
| 2       | `one2`                                  |
| 3       | `one23`                                 |
| 17      | `one234567891011121314151617`           |
| 18      | `one1718`                               |
| 19      | `one171819`                             |

Every merge is cumulative from run 1, whatever its name.

### The argument count

The script accepts 6 arguments, or 11 arguments when the cell arrives as six
separate words. The second form exists because the job launcher on Sooner
splits the quoted cell before the script starts.

## parallelNruns.sh

### Synopsis

```bash
./parallelNruns.sh stem highres symm cell imagedir nruns
```

Run it on a login node. The script refuses to run inside a SLURM job.

### Behavior

The script has three modes and calls itself through `sbatch`. The variable
`PNR_MODE` selects the mode. You never set it yourself.

| Mode     | Where it runs       | What it does                                                         |
|:---------|:--------------------|:---------------------------------------------------------------------|
| `submit` | Login node          | Checks the arguments and submits the job array and the merge job.    |
| `array`  | One node per run    | Runs `autoxds` on the run whose number is `SLURM_ARRAY_TASK_ID`.     |
| `merge`  | One node            | Screens the runs and merges the accepted runs with `multiscale`.     |

The merge job is submitted with `--dependency=afterany:<array job>`. SLURM
holds it until every task of the array has ended. The dependency is
`afterany` and not `afterok`, so the merge still runs when a run fails.

The settings travel to the jobs as environment variables that begin with
`PNR_`. They are not passed as arguments, because the job launcher on Sooner
splits quoted arguments.

### Environment variables

Place these before the command.

| Variable          | Description                                    | Default                                    |
|:------------------|:-----------------------------------------------|:-------------------------------------------|
| `PARTITION`       | Partition for the autoxds tasks                | `32gb_20core`                              |
| `CPUS`            | Cores per autoxds task                         | `20`                                       |
| `MEM`             | Memory per autoxds task                        | `28G`                                      |
| `TIME`            | Time limit per autoxds task                    | `04:00:00`                                 |
| `MAXPAR`          | Most tasks to run at once, where 0 means all   | `0`                                        |
| `MERGE_PARTITION` | Partition for the merge job                    | value of `PARTITION`                       |
| `MERGE_CPUS`      | Cores for the merge job                        | `4`                                        |
| `MERGE_MEM`       | Memory for the merge job                       | `8G`                                       |
| `MERGE_TIME`      | Time limit for the merge job                   | `04:00:00`                                 |
| `MERGEDIR`        | Name of the merge directory                    | `runs1to<nruns>`                           |
| `FRIEDEL`         | `true` merges the Bijvoet pairs, `false` keeps them separate | `true`                       |
| `NIMAGES`         | Value passed to `autoxds` with `-end` (see the limitations) | `1800`                        |
| `AUTOXDS`         | Path to `autoxds.sh`                           | `~/software/autoxds4sooner/autoxds.sh`     |
| `MULTISCALE`      | Path to `multiscale.sh`                        | `~/software/autoxds4sooner/multiscale.sh`  |

### Log files

The log files are written in the directory where you ran the script.

| File                                        | Written by            |
|:--------------------------------------------|:----------------------|
| `parallelNruns_<stem>_<jobid>_<run>.out`    | Each array task       |
| `parallelNruns_<stem>_<jobid>_<run>.err`    | Each array task       |
| `parallelNruns_<stem>_merge_<jobid>.out`    | The merge job         |
| `parallelNruns_<stem>_merge_<jobid>.err`    | The merge job         |

## The FRIEDEL setting

Both scripts read the environment variable `FRIEDEL` and pass its value to
`autoxds` and to `multiscale` with the option `-friedel`.

| Value   | Meaning                                                                                  |
|:--------|:-----------------------------------------------------------------------------------------|
| `true`  | Friedel's law holds. The Bijvoet pairs are merged. This is the default.                  |
| `false` | The Bijvoet pairs are kept separate, and the anomalous differences are preserved.        |

The value is not case sensitive. Any other value stops the script with exit
code 2 before a run is processed or a job is submitted. Each job prints the
value near the top of its log.

```bash
sbatch --export=ALL,FRIEDEL=false cumulativeNruns.sh stem highres symm cell imagedir nruns
FRIEDEL=false ./parallelNruns.sh stem highres symm cell imagedir nruns
```

In `parallelNruns.sh` the value travels to the array tasks and to the merge
job as `PNR_FRIEDEL`, so every run and the merge use the same choice.

## Screening rules

Both scripts apply the same rules before every merge.

1. A run is omitted when the file `<stem>_<run>_xds/<stem>_<run>_xds.mtz` is
   missing or empty. `autoxds` exits with a success status when indexing,
   integration, or scaling fails, so this file is the reliable sign of
   success.
2. The space group number of each remaining run is read from its MTZ header
   with `mtzdmp`.
3. The reference space group is the most common one among the runs. When two
   space groups are equally common, the one given on the command line wins.
4. A run is omitted when its space group differs from the reference.
5. The accepted runs are passed to `multiscale` by name with `-data`. Other
   `_xds` directories in `imagedir` are never picked up.
6. The merge is skipped when fewer than two runs are accepted.

Two warnings can appear in the report.

- The reference space group differs from the requested one. This means that
  most runs came out in a space group other than the one on the command line.
- `mtzdmp` could not read the space groups. In this case the space groups
  are not compared and every run with an MTZ file is passed to `multiscale`.

## Output files

All output is written in `imagedir`.

### Per run, in `<stem>_<run>_xds`

| File                          | Content                                             |
|:------------------------------|:----------------------------------------------------|
| `IDXREF.LP`                   | XDS indexing log                                    |
| `CORRECT.LP`                  | XDS integration and correction log                  |
| `XSCALE.LP`                   | XSCALE log                                          |
| `<stem>_<run>_xds.mtz`        | Unmerged reflections, the input for the merge       |
| `<stem>_<run>_pointless.log`  | POINTLESS log                                       |
| `<stem>_<run>_aimless.mtz`    | Scaled and merged reflections for this run          |
| `<stem>_<run>_aimless.log`    | AIMLESS log with the statistics for this run        |
| `<stem>_<run>_truncate.mtz`   | Structure factor amplitudes for this run            |

When `autoxds` is run again on the same run, the existing directory is
renamed with the suffix `_old`.

### Per merge, in the merge directory

| File                    | Content                                               |
|:------------------------|:------------------------------------------------------|
| `runs_screened.txt`     | Screening report with the runs used and omitted       |
| `merge_pointless.log`   | POINTLESS log for the combined runs                   |
| `merge_aimless.mtz`     | Scaled and merged reflections                         |
| `merge_aimless.log`     | AIMLESS log with the merged statistics                |
| `merge_truncate.mtz`    | Structure factor amplitudes                           |

When a merge is repeated, the existing merge directory is renamed with the
suffix `_old`.

## Exit codes

| Code | Meaning                                                                          |
|:-----|:---------------------------------------------------------------------------------|
| 0    | Success. Every run was processed and included in the merge.                      |
| 1    | A problem during processing: a missing directory or image, a failed run, a run omitted from the merge, or a merge that was not written. |
| 2    | A usage error: a wrong argument count, a number of runs that is not a positive integer, a `FRIEDEL` value other than `true` or `false`, or `parallelNruns.sh` submitted with `sbatch`. |

## Limitations

- Both scripts pass `-end NIMAGES` to `autoxds`. The current `autoxds` has
  no `-end` option and ignores it, so every image of each run is processed
  whatever the value of `NIMAGES`. The option that `autoxds` reads is `-last`.
- The first image of each run must be named `<stem>_<run>_00001.cbf`.
- The paths to XDS and CCP4 are set for Sooner in the scripts. Edit the
  `export PATH` line for another cluster.
- All tasks of the job array work in `imagedir` at the same time. Each
  `autoxds` task writes only into its own `<stem>_<run>_xds` directory.
