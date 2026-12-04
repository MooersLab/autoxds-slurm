# Reference for autoxds-slurm

This page documents the scripts in full. See the [README](../README.md) for
the installation steps and the tutorial, and see
[resolution-limit.md](resolution-limit.md) for a guide to finding the
high-resolution limit.

| Script                              | Section                                             |
|:------------------------------------|:----------------------------------------------------|
| `cumulativeNruns.sh`                | [cumulativeNruns.sh](#cumulativenrunssh)            |
| `parallelNruns.sh`                  | [parallelNruns.sh](#parallelnrunssh)                |
| `oneRunDminFind.sh`                 | [oneRunDminFind.sh](#onerundminfindsh)              |
| `oneRunDminSelect.sh` and the `dmin-select` skill | [oneRunDminSelect.sh](#onerundminselectsh) |
| The six scripts in `examples`       | [Single-run scripts](#single-run-scripts-in-examples) |
| `mac/sbatch`                        | [The stand-in for sbatch](#the-stand-in-for-sbatch) |

## Arguments shared by the multi-run scripts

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
| `XDS_MODULE` | Module that supplies XDS                      | `XDS/20260616`                             |
| `DURIN_MODULE` | Module that supplies the Durin plugin for XDS | `durin/2026.08-GCCcore-14.3.0` |
| `CCP4_MODULE` | Module that supplies CCP4                    | `ccp4/9.0.005`                             |
| `AUTOXDS`    | Path to `autoxds.sh`                          | `$AUTOXDS_HOME/autoxds.sh`     |
| `MULTISCALE` | Path to `multiscale.sh`                       | `$AUTOXDS_HOME/multiscale.sh`  |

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
| `submit` | Login node          | Checks the arguments and submits the autoxds array and the merge array. |
| `array`  | One node per run    | Runs `autoxds` on the run whose number is `SLURM_ARRAY_TASK_ID`.     |
| `merge`  | One node per merge  | Screens runs 1 to K and merges the accepted runs with `multiscale`.  |

The merge array is submitted with `--dependency=afterany:<autoxds array>`.
SLURM holds it until every task of the autoxds array has ended. The
dependency is `afterany` and not `afterok`, so the merges still run when a
run fails.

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
| `MERGE_TIME`      | Time limit for the merge job                   | `24:00:00`                                 |
| `MERGE_EVERY`     | Merge after every Y runs, where 0 means only the final merge | `0`                          |
| `MERGE_MAXPAR`    | Most merges to run at once, where 0 means all  | `0`                                        |
| `MERGEDIR`        | Name of the final merge directory              | `runs1to<nruns>`                           |
| `FRIEDEL`         | `true` merges the Bijvoet pairs, `false` keeps them separate | `true`                       |
| `NIMAGES`         | Value passed to `autoxds` with `-end` (see the limitations) | `1800`                        |
| `XDS_MODULE`      | Module that supplies XDS                       | `XDS/20260616`                             |
| `DURIN_MODULE` | Module that supplies the Durin plugin for XDS | `durin/2026.08-GCCcore-14.3.0` |
| `CCP4_MODULE`     | Module that supplies CCP4                      | `ccp4/9.0.005`                             |
| `AUTOXDS`         | Path to `autoxds.sh`                           | `$AUTOXDS_HOME/autoxds.sh`     |
| `MULTISCALE`      | Path to `multiscale.sh`                        | `$AUTOXDS_HOME/multiscale.sh`  |

### The MERGE_EVERY setting

The merges are a second job array. Each task makes one merge, and the task
number K is the last run in that merge. The task screens runs 1 to K and
merges the accepted ones.

| `MERGE_EVERY` | Merge points for N runs                                   |
|:--------------|:----------------------------------------------------------|
| `0` (default) | N only                                                    |
| `Y`           | Y, 2Y, 3Y, and so on below N, and then N                  |
| `1`           | 2, 3, 4, and so on up to N, because a merge needs two runs |

- The final merge of all N runs is always made. It is not repeated when N is
  a multiple of Y.
- A value of Y larger than N gives only the final merge.
- The final merge is written to `MERGEDIR`, which defaults to
  `runs1to<nruns>`. Every earlier merge is written to `runs1to<K>`.
- The merges do not depend on one another, so they run at the same time.
  `MERGE_MAXPAR` limits how many run at once.
- Each merge has its own reference space group, found from runs 1 to K. An
  early merge can therefore settle on a different reference than the final
  merge when the early runs disagree.
- A value that is not 0 or a positive integer stops the script with exit
  code 2 before a job is submitted.

### Time limits

The autoxds tasks default to 4 hours each (`TIME`), and the merge jobs
default to 24 hours each (`MERGE_TIME`). The merge limit is longer because
the time for one merge grows as the square of the number of runs in it. In
one measured case a merge of 10 runs took 52 minutes, which extrapolates to
about 9 hours for 32 runs. See the timing tables in the README.

### Log files

The log files are written in the directory where you ran the script.

| File                                        | Written by            |
|:--------------------------------------------|:----------------------|
| `parallelNruns_<stem>_<jobid>_<run>.out`    | Each array task       |
| `parallelNruns_<stem>_<jobid>_<run>.err`    | Each array task       |
| `parallelNruns_<stem>_merge_<jobid>_<K>.out` | The merge of runs 1 to K |
| `parallelNruns_<stem>_merge_<jobid>_<K>.err` | The merge of runs 1 to K |

## oneRunDminFind.sh

### Synopsis

```bash
./oneRunDminFind.sh stem symm cell imagedir run dmin_start dmin_end increments
```

Run it on a login node. The script refuses to run inside a SLURM job.

| Position | Name         | Description                                                             |
|:---------|:-------------|:------------------------------------------------------------------------|
| 1        | `stem`       | Image file name before the run number.                                  |
| 2        | `symm`       | Space group number.                                                     |
| 3        | `cell`       | Six cell parameters in one pair of quotation marks.                     |
| 4        | `imagedir`   | Directory that holds the images.                                        |
| 5        | `run`        | Run number, a positive integer.                                         |
| 6        | `dmin_start` | First high-resolution limit to test, in Angstroms.                      |
| 7        | `dmin_end`   | Last high-resolution limit to test, in Angstroms.                       |
| 8        | `increments` | A whole number is the number of increments. A number with a decimal point is the size of each increment in Angstroms. |

### The list of limits

| `dmin_start` | `dmin_end` | `increments` | Limits tested                          |
|:-------------|:-----------|:-------------|:---------------------------------------|
| `2.00`       | `1.50`     | `5`          | 2.00 1.90 1.80 1.70 1.60 1.50          |
| `2.00`       | `1.50`     | `0.10`       | 2.00 1.90 1.80 1.70 1.60 1.50          |
| `2.00`       | `1.45`     | `0.25`       | 2.00 1.75 1.50 1.45                    |
| `1.50`       | `2.00`     | `0.25`       | 1.50 1.75 2.00                         |
| `2.0`        | `1.5`      | `4`          | 2.000 1.875 1.750 1.625 1.500          |

- A count of N increments gives N + 1 tests, because both ends are tested.
- With a size, the end limit is added when the steps do not land on it.
- The search can run in either direction.
- The limits are written with two decimals. More decimals are used when two
  cannot represent the values, or when an argument has more than two.
- More than 200 tests are refused.

### Behavior

The script has three modes and calls itself through `sbatch`. The variable
`DMF_MODE` selects the mode. You never set it yourself.

| Mode      | Where it runs      | What it does                                                          |
|:----------|:-------------------|:----------------------------------------------------------------------|
| `submit`  | Login node         | Checks the arguments, builds the list of limits, and submits the two jobs. |
| `array`   | One node per limit | Runs `autoxds` on the run with one limit.                             |
| `summary` | One node           | Writes the table and the suggested limit.                             |

Each array task follows these steps.

1. It creates the directory `work_<limit>A` in the output directory and
   fills it with links to the images of the run.
2. It runs `autoxds` there, which writes `<stem>_<run>_xds`.
3. It moves that directory to `<stem>_<run>_<limit>A_xds`. An earlier
   directory of that name is kept once with the suffix `_old`.
4. It removes the working directory and its links.
5. It copies the summary table from the AIMLESS log to
   `<stem>aimlessRun<run>_<limit>A_Summary.txt`.

The summary job is submitted with `--dependency=afterany:<array job>`, so
the table is written even when a test fails.

### Output

All output is written to `<imagedir>/<stem>_<run>_dminFind`, or to the
directory named in `OUTDIR`.

| File or directory                              | Content                                         |
|:-----------------------------------------------|:------------------------------------------------|
| `<stem>_<run>_<limit>A_xds`                    | `autoxds` output for one test                   |
| `<stem>aimlessRun<run>_<limit>A_Summary.txt`   | AIMLESS summary table for one test              |
| `dminFind_summary.txt`                         | One line per test and the suggested limit       |

The directory and file names match those written by `summary-rename-dir`
with the label `<limit>A`.

The columns of `dminFind_summary.txt` are as follows.

| Column       | Source in the AIMLESS summary table                               |
|:-------------|:------------------------------------------------------------------|
| `Dmin(A)`    | The limit that was tested                                         |
| `Status`     | `ok`, or `failed` when the test has no summary table              |
| `Rmeas`      | `Rmeas (all I+ & I-)`, outer shell                                |
| `I/sd(I)`    | `Mean((I)/sd(I))`, outer shell                                    |
| `CC(1/2)`    | `Mn(I) half-set correlation CC(1/2)`, outer shell                 |
| `Compl(%)`   | `Completeness`, outer shell                                       |
| `Mult`       | `Multiplicity`, all data                                          |
| `AimlessEst` | The first limit under `Estimates of resolution limits: overall`   |

A value is `NA` when its line is missing from the table.

### The suggested limit

The suggestion is the highest resolution tested whose outer shell has a
CC(1/2) of at least `CC_MIN`. It uses no other statistic. The script adds a
note when the suggestion is the highest resolution in the search, because
the true limit may then lie beyond it. It reports that no test passed when
every outer shell is below the threshold.

### Environment variables

| Variable     | Description                                              | Default                                |
|:-------------|:---------------------------------------------------------|:---------------------------------------|
| `PARTITION`  | Partition for the tests                                  | `32gb_20core`                          |
| `CPUS`       | Cores per test                                           | `20`                                   |
| `MEM`        | Memory per test                                          | `28G`                                  |
| `TIME`       | Time limit per test                                      | `04:00:00`                             |
| `MAXPAR`     | Most tests to run at once, where 0 means all             | `0`                                    |
| `FRIEDEL`    | `true` merges the Bijvoet pairs, `false` keeps them separate | `true`                             |
| `LAST`       | Last image to process                                    | all images                             |
| `CC_MIN`     | Lowest acceptable CC(1/2) in the outer shell             | `0.30`                                 |
| `OUTDIR`     | Name of the output directory                             | `<stem>_<run>_dminFind`                |
| `XDS_MODULE` | Module that supplies XDS                                 | `XDS/20260616`                         |
| `DURIN_MODULE` | Module that supplies the Durin plugin for XDS | `durin/2026.08-GCCcore-14.3.0` |
| `CCP4_MODULE` | Module that supplies CCP4                               | `ccp4/9.0.005`                         |
| `AUTOXDS`    | Path to `autoxds.sh`                                     | `$AUTOXDS_HOME/autoxds.sh` |

### Log files

| File                                               | Written by       |
|:---------------------------------------------------|:-----------------|
| `oneRunDminFind_<stem>_<run>_<jobid>_<task>.out`   | Each test        |
| `oneRunDminFind_<stem>_<run>_summary_<jobid>.out`  | The summary job  |

The task number is the position of the limit in the list, starting at 1.

## oneRunDminSelect.sh

### Synopsis

```bash
sbatch oneRunDminSelect.sh folder model criteria
```

| Position | Name       | Description                                                             |
|:---------|:-----------|:------------------------------------------------------------------------|
| 1        | `folder`   | Folder written by `oneRunDminFind.sh`. It holds the subfolders with the results of the resolution tests. |
| 2        | `model`    | Name of an Ollama model, for example `llama3.1:8b`.                     |
| 3        | `criteria` | Resolution criteria in plain English or in the structured form. Every argument from the third onward is joined into the criteria, because the job launcher on Sooner splits quoted arguments. |

### The parts

| File                                  | Role                                                                 |
|:--------------------------------------|:---------------------------------------------------------------------|
| `oneRunDminSelect.sh`                 | SLURM job. Loads Ollama, starts a private server, and runs the program. |
| `skills/dmin-select/SKILL.md`         | The skill. Instructions that the language model follows.            |
| `skills/dmin-select/dmin_select.py`   | The program. Reads the tables, checks the criteria, and makes the selection. |

### Behavior of the job

1. It checks the arguments, the skill directory, and `python3`.
2. It loads the module in `OLLAMA_MODULE`.
3. It finds a free port, sets `OLLAMA_HOST` to `127.0.0.1:<port>`, and starts
   `ollama serve` in the background. The private port keeps the job apart
   from other Ollama servers on the node.
4. It waits up to 60 seconds for the server to answer.
5. It checks that the model is installed with `ollama show`. When the model
   is missing, the job lists the installed models and stops, unless `PULL` is
   `yes`.
6. It runs `dmin_select.py` with the folder, the criteria, the model, and the
   address of the server.
7. It stops the server when the job ends, whatever the outcome.

### Division of work between the model and the program

| Task                                                     | Done by     |
|:---------------------------------------------------------|:------------|
| Turn criteria in plain English into the structured form  | The model   |
| Validate the structured criteria                         | The program |
| Read the AIMLESS summary tables                          | The program |
| Compare the statistics with the criteria                 | The program |
| Select the limit                                         | The program |
| Write a commentary of at most 120 words                  | The model   |
| Discard a commentary with a number that is not in the data | The program |

The model is called with a temperature of 0. It is asked for the criteria as
JSON, and it is asked a second time when the first reply is invalid. A second
invalid reply ends the job with a usage error. Criteria that are already in
the structured form are not sent to the model for interpretation.

### Criteria in the structured form

```text
statistic operator value [(shell)]
```

| Statistic       | Line in the AIMLESS summary table        | Larger is better | Range of the threshold |
|:----------------|:-----------------------------------------|:-----------------|:-----------------------|
| `cc_half`       | `Mn(I) half-set correlation CC(1/2)`     | Yes              | 0 to 1                 |
| `i_over_sigma`  | `Mean((I)/sd(I))`                        | Yes              | 0 to 1000              |
| `completeness`  | `Completeness`                           | Yes              | 0 to 100               |
| `multiplicity`  | `Multiplicity`                           | Yes              | 0 to 10000             |
| `rmeas`         | `Rmeas (all I+ & I-)`                    | No               | 0 to 100               |
| `rpim`          | `Rpim (all I+ & I-)`                     | No               | 0 to 100               |
| `rmerge`        | `Rmerge (all I+ and I-)`                 | No               | 0 to 100               |

- The operators are `>=`, `<=`, `>`, and `<`. The operator `=` is read as
  `>=` when larger is better and as `<=` otherwise.
- The shell is `outer`, `overall`, or `inner`. The default is `outer`.
- Criteria are separated by commas, semicolons, or the word `and`.
- A completeness between 0 and 1 is read as a fraction and converted to
  percent.
- A threshold outside the range in the table is a usage error.
- When no criteria are given to the program, it uses `cc_half >= 0.30`.

### The selection rule

1. A test is usable when its summary table has at least one statistic of the
   outer shell. Other tests are listed as failed.
2. A test passes when every criterion holds. A statistic that is missing
   from the table fails its criterion.
3. The passing test with the highest resolution is selected. The resolution
   is the `High resolution limit` of all data in the table, which can differ
   from the limit that was requested.
4. When no test passes, each test receives a score. The score is the sum,
   over the criteria, of the amount by which the test misses the threshold,
   as a fraction of the threshold. The test with the lowest score is named as
   the closest, and nothing is selected.

### Where the tests are read from

1. Files named `<stem>aimlessRun<run>_<limit>A_Summary.txt` in the folder.
2. When there are none, the files `*_aimless.log` in the subfolders named
   `<stem>_<run>_<limit>A_xds`.

A subfolder without a summary table counts as a failed test. Subfolders that
end in `_old` are ignored.

### Output

| File                             | Content                                                        |
|:---------------------------------|:---------------------------------------------------------------|
| `dminSelect_report.txt`          | The criteria as applied, the table, the result, and the commentary |
| `dminSelect_report.json`         | The criteria, the selected limit, and the outer-shell statistics of every test |
| `dminSelect_ollama_server.log`   | The log of the private Ollama server                           |
| `oneRunDminSelect_<jobid>.out`   | The job log, written where the job was submitted               |

All but the last are written in the folder.

### Environment variables

Pass these with `sbatch --export=ALL,NAME=value`.

| Variable        | Description                                                    | Default            |
|:----------------|:---------------------------------------------------------------|:-------------------|
| `OLLAMA_MODULE` | Module that supplies Ollama. An empty string loads no module.  | `ollama`           |
| `OLLAMA_MODELS` | Directory that holds the models, read by Ollama itself         | set by the module  |
| `AUTOXDS_SLURM` | Directory of this repository, where the skill is found         | `~/autoxds-slurm`  |
| `COMMENTARY`    | Set to `no` to skip the commentary                             | `yes`              |
| `PULL`          | Set to `yes` to download a missing model with `ollama pull`    | `no`               |

The job requests 20 cores, 28 GB, and 1 hour in the `32gb_20core` partition.
Override these on the `sbatch` command line, for example to request a GPU
node for a large model.

### Running the program without a job

```bash
python3 skills/dmin-select/dmin_select.py folder [--criteria TEXT] [--model NAME]
    [--ollama-host URL] [--skill FILE] [--no-commentary] [--output NAME]
```

Without `--model`, the criteria must be in the structured form, and no
language model is involved.

### Exit codes of the selection

| Code | Meaning                                                                        |
|:-----|:-------------------------------------------------------------------------------|
| 0    | A limit was selected that meets every criterion.                               |
| 1    | No test meets every criterion, or the job could not start Ollama or find the model. |
| 2    | A usage error: missing arguments, a folder without tests, criteria that could not be understood, an unknown statistic, a threshold out of range, or a server that did not answer. |

## Single-run scripts in examples

Each of the three examples comes in two forms. The plain form reads its
settings from variables at the top of the file. The form whose name ends in
`CL` reads them from the command line. A seventh script, `oneRunImageOnly.sh`,
takes only the name of the first image. All seven are submitted with `sbatch`.

| Script                      | Bijvoet pairs | Structure solution | Settings     |
|:----------------------------|:--------------|:-------------------|:-------------|
| `oneRun.sh`                 | Merged        | No                 | In the file  |
| `oneRunSAD.sh`              | Separate      | No                 | In the file  |
| `oneRunSAD2structure.sh`    | Separate      | Yes                | In the file  |
| `oneRunCL.sh`               | Merged        | No                 | Command line |
| `oneRunSADCL.sh`            | Separate      | No                 | Command line |
| `oneRunSAD2structureCL.sh`  | Separate      | Yes                | Command line |
| `oneRunImageOnly.sh`        | Default of `autoxds` | No          | None, apart from the image name |

### Synopsis

```bash
sbatch oneRunCL.sh stem highres symm cell imagedir run
sbatch oneRunSADCL.sh stem highres symm cell imagedir run
sbatch oneRunSAD2structureCL.sh stem highres symm cell imagedir run anomatom natom [ntry]
sbatch oneRunImageOnly.sh firstimage
```

The first six arguments are those of the multi-run scripts, with the run
number in place of the number of runs.

| Name       | Description                                                  |
|:-----------|:-------------------------------------------------------------|
| `run`      | Run number, a positive integer.                              |
| `anomatom` | Symbol of the anomalous scatterer, for example `Se` or `S`.  |
| `natom`    | Number of anomalous scatterers to find, a positive integer.  |
| `ntry`     | Number of SHELXD tries. Optional, with a default of 50.      |
| `firstimage` | Name of the first image of the run, as an absolute path or a path relative to the directory of submission. For `oneRunImageOnly.sh` only. |

The plain forms hold the same values in the variables `STEM`, `RUN`,
`HIGHRES`, `SYMM`, `CELL`, `IMAGEDIR`, `LAST`, `ANOMATOM`, `NATOM`, and
`NTRY`.

### The argument count

Like `cumulativeNruns.sh`, the command-line forms accept the cell as one
quoted argument or as six separate words, because the job launcher on Sooner
splits the quoted cell.

| Script                      | Cell quoted | Cell split into six words |
|:----------------------------|:------------|:--------------------------|
| `oneRunCL.sh`               | 6           | 11                        |
| `oneRunSADCL.sh`            | 6           | 11                        |
| `oneRunSAD2structureCL.sh`  | 8 or 9      | 13 or 14                  |

### Behavior

1. The script loads the XDS, Durin, and CCP4 modules and changes to
   `imagedir`.
2. It runs `autoxds` on `<stem>_<run>_00001.cbf` with `-friedel true` or
   `-friedel false`.
3. It exits with status 1 when `<stem>_<run>_xds/<stem>_<run>_xds.mtz` is
   missing, because `autoxds` itself reports success after a failure.

The two structure-solution scripts continue with these steps.

4. They check that `solve_structure_lite`, `shelxc`, `shelxd`, and `shelxe`
   can be found.
5. They run `solve_structure_lite` on `<stem>_<run>_xds/<stem>_<run>_truncate.mtz`
   with the options `-anomatom`, `-natom`, and `-ntry`. The cell and the
   space group are read from the MTZ file.
6. They exit with status 1 when SHELXD writes no `<stem>_<run>_fa.pdb`.

`oneRunImageOnly.sh` differs in these ways.

- It takes exactly one argument. Any other count is a usage error with
  status 2.
- It exits with status 1 when the image does not exist.
- It changes to the directory of the image and runs `autoxds` with the image
  name and no option, apart from `-last` when `LAST` is set. The space
  group, the cell, the resolution limit, and the treatment of the Bijvoet
  pairs are the defaults of `autoxds`.
- It takes the name of the output directory from the image name by removing
  the extension and the last field. Both `xtal_1_00001.cbf` and
  `xtal_1_master.h5` give `xtal_1_xds`. An image name without an underscore
  is a usage error with status 2.
- It exits with status 1 when `<stem>_<run>_xds/<stem>_<run>_xds.mtz` is
  missing.

`autoxds` has its own option `-sad`, which calls `solve_structure_lite` with
its defaults of sulfur and 8 sites. These scripts call `solve_structure_lite`
directly so that you can set the scatterer and the number of sites.

### Environment variables

Pass these with `sbatch --export=ALL,NAME=value`.

| Variable     | Description                                    | Default                                                       |
|:-------------|:-----------------------------------------------|:--------------------------------------------------------------|
| `LAST`       | Last image to process, passed as `-last`       | all images                                                    |
| `XDS_MODULE` | Module that supplies XDS                       | `XDS/20260616`                                                |
| `DURIN_MODULE` | Module that supplies the Durin plugin for XDS | `durin/2026.08-GCCcore-14.3.0` |
| `CCP4_MODULE` | Module that supplies CCP4 and SHELX           | `ccp4/9.0.005`                                                |
| `AUTOXDS`    | Path to `autoxds.sh`                           | `$AUTOXDS_HOME/autoxds.sh`                        |
| `SOLVE`      | Path to `solve_structure_lite`                 | `$AUTOXDS_HOME/autoxdsfiles/solve_structure_lite` |
| `SHELX_BIN`  | Directory that holds other copies of the SHELX programs | not set, so the copies in the CCP4 module are used   |
| `CCP4_BIN`   | Directory of CCP4 programs to add to the `PATH` | not set                                                      |

### SLURM settings

Each script requests 20 cores, 28 GB, and 4 hours in the `32gb_20core`
partition. Override any of these on the `sbatch` command line. The log files
are named after the script, for example `oneRunCL_<jobid>.out`.

### Output of the structure solution

These files are written into `<stem>_<run>_xds`.

| File                                                    | Content                                |
|:--------------------------------------------------------|:---------------------------------------|
| `<stem>_<run>.sca`                                      | Intensities in Scalepack format        |
| `<stem>_<run>_shelxc.log`                               | SHELXC log                             |
| `<stem>_<run>_shelxd.log`                               | SHELXD log                             |
| `<stem>_<run>_fa.pdb`                                   | Heavy atom sites                       |
| `<stem>_<run>_shelxe.log` and `<stem>_<run>_shelxe_i.log` | SHELXE logs for the two hands        |
| `<stem>_<run>.pdb` and `<stem>_<run>_i.pdb`             | Traced polyalanine models              |

## The XDS, Durin, and CCP4 modules

Every script loads three modules before it calls `autoxds`.

```bash
module load XDS/20260616
module load durin/2026.08-GCCcore-14.3.0
module load ccp4/9.0.005
```

Durin is the plugin that XDS depends upon to read HDF5 images. The CCP4
module supplies POINTLESS, AIMLESS, TRUNCATE, MTZDMP, SHELXC, SHELXD, and
SHELXE.

| Variable        | Default                         | Effect of another value                                      |
|:----------------|:--------------------------------|:-------------------------------------------------------------|
| `XDS_MODULE`    | `XDS/20260616`                  | That module is loaded. An empty string loads no XDS module.  |
| `DURIN_MODULE`  | `durin/2026.08-GCCcore-14.3.0`  | That module is loaded. An empty string loads no Durin module. |
| `CCP4_MODULE`   | `ccp4/9.0.005`                  | That module is loaded. An empty string loads no CCP4 module. |
| `CCP4_BIN`      | not set                         | The named directory is added to the front of the `PATH`.     |

- The modules are loaded in the order XDS, Durin, and CCP4.
- A job stops with exit code 1 when a module fails to load.
- When a module is skipped with an empty string, its programs must be on
  your `PATH`.
- When the job has not inherited the `module` command, the scripts look for
  the setup file of the module system in the usual places.
- When no `module` command can be found, the scripts print a warning for
  each module and continue.
- In `parallelNruns.sh` and `oneRunDminFind.sh`, the modules are loaded
  inside each job and not on the login node.
- The scripts no longer add `/opt/oscer/software-el9/ccp4/9.0.005/ccp4-9/bin`
  to the `PATH`. Set `CCP4_BIN` to that directory if you need it.

## The helper scripts and AUTOXDS_HOME

Every script takes the SSRL helper scripts from one folder, named in
`AUTOXDS_HOME`.

| File in `AUTOXDS_HOME`                 | Used by                                              |
|:---------------------------------------|:-----------------------------------------------------|
| `autoxds.sh`                           | Every script that processes images                   |
| `multiscale.sh`                        | `cumulativeNruns.sh` and `parallelNruns.sh`          |
| `autoxdsfiles/solve_structure_lite`    | The two structure-solution examples                  |

| Computer | Default of `AUTOXDS_HOME`                                                       |
|:---------|:--------------------------------------------------------------------------------|
| Sooner and other Linux computers | `~/software/autoxds4sooner`                             |
| Mac      | `~/software/autoxds4mac`, or `~/software/autoxds` when only that folder holds `autoxds.sh` |

The variables `AUTOXDS`, `MULTISCALE`, and `SOLVE` still name single files
and win over `AUTOXDS_HOME`.

## Defaults on a Mac

A script treats the computer as a Mac when `uname -s` prints `Darwin`.

| Setting         | Default on a Mac                                                    |
|:----------------|:--------------------------------------------------------------------|
| `XDS_MODULE`    | Empty. No module is loaded.                                         |
| `DURIN_MODULE`  | Empty. No module is loaded.                                         |
| `CCP4_MODULE`   | Empty. No module is loaded.                                         |
| `OLLAMA_MODULE` | Empty. `ollama` is taken from the `PATH`.                           |
| `CCP4_BIN`      | `/Applications/ccp4-9.0/ccp4-9/bin`, when that folder exists.       |
| `AUTOXDS_HOME`  | As in the table above.                                              |

A value that you set yourself always wins. A module that you name
explicitly is loaded on a Mac too. See [macos.md](macos.md) for the setup.

## The stand-in for sbatch

`mac/sbatch` takes the place of `sbatch` on a computer without SLURM. It runs
each job on that computer at once and returns when the job has finished.

### Synopsis

```bash
export PATH="$HOME/autoxds-slurm/mac:$PATH"
sbatch [options] script [arguments]
```

### Options

| Option                          | Effect                                                              |
|:--------------------------------|:--------------------------------------------------------------------|
| `--parsable`                    | Prints only the job number.                                         |
| `--array=SPEC`                  | Runs one task per number. `SPEC` is a range, a list, or a mixture, with an optional limit after `%`. |
| `--cpus-per-task=N`             | Sets how many tasks run at once (see below).                        |
| `--output=FILE`, `--error=FILE` | Names the log files. `%j`, `%A`, `%a`, and `%x` are filled in. Without `--error`, both streams go to the output file. |
| `--job-name=NAME`               | Names the job, for `%x` and for the messages.                       |
| `--export=ALL,NAME=value`       | Passes the variables to the job. The rest of the environment is always passed. |
| `--wait`                        | Returns the exit status of the job.                                 |
| `--dependency=...`              | Accepted. It is met by its nature, because jobs run in the order of submission. |
| Other options                   | Ignored, among them `--partition`, `--mem`, `--time`, `--nodes`, and `--ntasks`. |

The `#SBATCH` lines of the script are read up to its first command. An option
on the command line wins over the same option in the script.

### Tasks at once

```text
tasks at once = cores of the computer / --cpus-per-task, and at least 1
```

The limit after `%` in `--array` and the variable `LOCAL_SBATCH_MAXPAR` can
lower the number, but not raise it. Memory is not considered.

### Variables set for the job

`SLURM_JOB_ID`, `SLURM_JOB_NAME`, `SLURM_CPUS_PER_TASK`, `SLURM_SUBMIT_DIR`,
and for an array also `SLURM_ARRAY_JOB_ID` and `SLURM_ARRAY_TASK_ID`.

### Settings

| Variable               | Description                                           | Default            |
|:-----------------------|:------------------------------------------------------|:-------------------|
| `LOCAL_SBATCH_CORES`   | Number of cores to plan with                          | all cores          |
| `LOCAL_SBATCH_MAXPAR`  | Most tasks to run at once                             | no extra limit     |
| `LOCAL_SBATCH_STATE`   | Folder that keeps the last job number                 | `~/.local_sbatch`  |
| `LOCAL_SBATCH_FORCE`   | Set to `1` to run beside a real SLURM                 | not set            |

### Differences from the real sbatch

- The command returns when the job has finished, not when it is queued.
- Its exit status is 0 when the job was started, whatever the job returned,
  unless `--wait` is given. This matches the real command, which reports only
  that a job was accepted.
- A quoted argument stays one argument. The job launcher on Sooner splits it.
- There is no queue and there are no companion commands such as `squeue`.
- The stand-in refuses to run when `scontrol` is on the `PATH`, so that it
  cannot hide a real SLURM by accident.

## The FRIEDEL setting

`cumulativeNruns.sh` and `parallelNruns.sh` read the environment variable
`FRIEDEL` and pass its value to `autoxds` and to `multiscale` with the option
`-friedel`. `oneRunDminFind.sh` reads it too and passes it to `autoxds`. The
single-run scripts in `examples` do not read it, because each one fixes the
choice.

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
| 0    | Success. Every run was processed and included in the merge. For the single-run scripts and `oneRunDminFind.sh`, every step or test succeeded. |
| 1    | A problem during processing: a missing directory or image, a failed run, a run omitted from the merge, a merge that was not written, a failed resolution test, a module that did not load, or a structure solution that wrote no sites. |
| 2    | A usage error: a wrong argument count, a number of runs that is not a positive integer, a `FRIEDEL` value other than `true` or `false`, a `MERGE_EVERY` value that is not an integer, or `parallelNruns.sh` or `oneRunDminFind.sh` submitted with `sbatch`. |

## Limitations

- `cumulativeNruns.sh` and `parallelNruns.sh` pass `-end NIMAGES` to
  `autoxds`. The current `autoxds` has no `-end` option and ignores it, so every image of each run is processed
  whatever the value of `NIMAGES`. The option that `autoxds` reads is `-last`.
  The single-run scripts and `oneRunDminFind.sh` use `-last` through the
  `LAST` setting.
- The first image of each run must be named `<stem>_<run>_00001.cbf`.
- The module names of XDS, Durin, and CCP4 are set for Sooner. Set
  `XDS_MODULE`, `DURIN_MODULE`, and `CCP4_MODULE` for another cluster.
- `mac/sbatch` and the defaults on a Mac were tested on Linux with a
  stand-in for `uname`, not on macOS itself.
- The scripts load Durin, but they still expect CBF images. The first image
  of each run must have the extension `.cbf`.
- `solve_structure_lite` sets the minimum distance between sites for sulfur
  before it reads `-anomatom`, so the distance does not change with the
  scatterer.
- The suggested limit of `oneRunDminFind.sh` rests on CC(1/2) alone. Use
  `oneRunDminSelect.sh` for other criteria.
- `oneRunDminSelect.sh` selects among the limits that were tested. It does
  not interpolate between them.
- The module name `ollama` and the way models are installed on Sooner are
  assumptions. Set `OLLAMA_MODULE` and `OLLAMA_MODELS` to match the cluster.
- All tasks of the job array work in `imagedir` at the same time. Each
  `autoxds` task writes only into its own `<stem>_<run>_xds` directory.
