# Finding the high-resolution limit

The high-resolution limit decides which reflections enter scaling and
merging. Set it too low and you discard useful data. Set it too high and the
outer shell holds mostly noise. The usual way to find the limit is to process
one run several times with different limits and to compare the statistics of
the outer shell.

This page shows two ways to do that, and a way to choose among the results.

1. An iterative search with `examples/oneRunCL.sh`, one limit at a time,
   where you inspect each result before choosing the next limit.
2. An automatic search with `oneRunDminFind.sh`, which tests a whole series
   of limits at once as a SLURM job array.
3. A selection with `oneRunDminSelect.sh`, which applies your own criteria
   to the results of the automatic search.

Both use the same example as the [README](../README.md). The crystal is
cubic with a unit cell of 114.10, 114.10, 114.10, 90.00, 90.00, 90.00, the
space group number 198 (P 2(1) 3) is a placeholder, the images are in
`/path/to/xtal`, and the stem is `xtal`.

## What to look for

The summary table that AIMLESS writes has three columns: all data, the inner
shell, and the outer shell. The outer shell tells you whether the limit is
sensible.

| Statistic in the outer shell | Common guide                                          |
|:-----------------------------|:------------------------------------------------------|
| CC(1/2)                      | At least about 0.30                                   |
| Mean I/sd(I)                 | At least about 1 to 2                                 |
| Completeness                 | Close to that of all data                             |
| Rmeas                        | Rises steeply near the limit, so read it with CC(1/2) |

AIMLESS also prints its own estimates of the limit below the table, on the
lines that begin with `Estimates of resolution limits`. These guides are
conventions and not rules. The right limit also depends on what you will do
with the data.

## The helper functions

The examples use `summary-rename-dir` from
[aimless-summary-table-extraction](https://github.com/MooersLab/aimless-summary-table-extraction).
It is a bash function. Clone that repository and load the function into your
shell on the login node.

```bash
git clone https://github.com/MooersLab/aimless-summary-table-extraction.git ~/aimless-summary-table-extraction
source ~/aimless-summary-table-extraction/summary-rename-dir.sh
```

The function takes the stem, the run number, and one or more labels.

```bash
summary-rename-dir <stem> <run> <label> [label ...]
```

It does two things, and both matter for an iterative search.

- It copies the summary table from `<stem>_<run>_xds/<stem>_<run>_aimless.log`
  to a text file named `<stem>aimlessRun<run>_<labels>_Summary.txt`, and it
  shows the table in the terminal.
- It renames the output directory to `<stem>_<run>_<labels>_xds`.

The renaming protects each result. When `autoxds` runs again on the same
run, it renames the existing `<stem>_<run>_xds` directory with the suffix
`_old`, and it deletes the previous `_old` directory. Without the renaming, a
third test would destroy the result of the first.

## Method 1: an iterative search with oneRunCL.sh

`examples/oneRunCL.sh` processes one run with the limit given on the command
line, so no file needs editing between tests.

```text
sbatch oneRunCL.sh stem highres symm cell imagedir run
```

### One test at a time

Work in the image directory, because `summary-rename-dir` looks for the
output directory there.

```bash
cd /path/to/xtal
```

Submit the first test with a conservative limit. The option `--wait` makes
`sbatch` return only when the job has finished, so the next command can
follow at once.

```bash
sbatch --wait ~/autoxds-slurm/examples/oneRunCL.sh xtal 2.00 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1
```

Examine the result and label it with the limit.

```bash
summary-rename-dir xtal 1 2.00A
```

```text
Wrote xtalaimlessRun1_2.00A_Summary.txt
Renamed xtal_1_xds to xtal_1_2.00A_xds
```

The table appears in the `more` viewer. Press the spacebar to page forward
and `q` to quit. Read CC(1/2) and I/sd(I) in the outer shell. If the outer
shell is still strong, extend the limit and repeat.

```bash
sbatch --wait ~/autoxds-slurm/examples/oneRunCL.sh xtal 1.80 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1
summary-rename-dir xtal 1 1.80A
```

```bash
sbatch --wait ~/autoxds-slurm/examples/oneRunCL.sh xtal 1.60 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1
summary-rename-dir xtal 1 1.60A
```

Stop when the outer shell falls below your criteria, and step back to the
last limit that passed. Each test leaves its own directory and summary file.

```bash
ls -d xtal_1_*A_xds xtalaimlessRun1_*_Summary.txt
```

```text
xtal_1_1.60A_xds  xtal_1_1.80A_xds  xtal_1_2.00A_xds
xtalaimlessRun1_1.60A_Summary.txt  xtalaimlessRun1_1.80A_Summary.txt  xtalaimlessRun1_2.00A_Summary.txt
```

### Several tests in a loop

When you already know the range, a loop removes the typing. It still pauses
at each table until you press `q`.

```bash
cd /path/to/xtal
source ~/aimless-summary-table-extraction/summary-rename-dir.sh

for dmin in 2.00 1.90 1.80 1.70 1.60 1.50; do
  sbatch --wait ~/autoxds-slurm/examples/oneRunCL.sh xtal "$dmin" 198 \
    '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1
  summary-rename-dir xtal 1 "${dmin}A"
done
```

### Compare the tests side by side

The summary files make the comparison a one-line command. The last column is
the outer shell.

```bash
grep -H "CC(1/2)" xtalaimlessRun1_*A_Summary.txt | grep "half-set"
```

```bash
grep -H "Mean((I)/sd(I))" xtalaimlessRun1_*A_Summary.txt
```

### Notes on the iterative search

- The tests run one after another, because every test writes to the same
  `xtal_1_xds` directory before it is renamed. Do not submit two tests of the
  same run at once from this directory.
- If you forget to rename a result, the next test moves it to
  `xtal_1_xds_old`. It survives one more test and is then deleted.
- For SAD data, use `examples/oneRunSADCL.sh` in the same way. It takes the
  same arguments and keeps the Bijvoet pairs separate.
- The multi-run scripts in this repository ignore the labeled directories,
  because they name the runs that they merge.
- The final choice does not need another test. The labeled directory for the
  chosen limit already holds the processed data.

## Method 2: an automatic search with oneRunDminFind.sh

`oneRunDminFind.sh` runs all of the tests at the same time and gathers the
results into one table. Use it when you know the range that you want to
search.

![Flowchart of oneRunDminFind.sh](../img/oneRunDminFind_flowchart.png)

The two thick bars enclose the tests, which run in parallel on separate
nodes. The table is written only when every test has finished.

```text
./oneRunDminFind.sh stem symm cell imagedir run dmin_start dmin_end increments
```

The last argument sets the spacing of the tests in one of two ways.

| `increments` | Meaning                                         | Example                                |
|:-------------|:------------------------------------------------|:---------------------------------------|
| Whole number | Number of increments between the two limits     | `5` gives 6 tests from 2.00 to 1.50 A  |
| With a decimal point | Size of each increment in Angstroms     | `0.10` steps by 0.10 A                 |

Run the script on a login node. Do not submit it with `sbatch`. These two
commands request the same six tests.

```bash
./oneRunDminFind.sh xtal 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1 2.00 1.50 5
```

```bash
./oneRunDminFind.sh xtal 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1 2.00 1.50 0.10
```

The script lists the limits and returns at once.

```text
Submitted autoxds job array 36620001 (tasks 1-6) to 32gb_20core
High-resolution limits to test: 2.00 1.90 1.80 1.70 1.60 1.50
Submitted summary job 36620002, held until array 36620001 has finished
FRIEDEL=true
The table will be in /path/to/xtal/xtal_1_dminFind/dminFind_summary.txt
Check progress with: squeue --me
```

### The results

Everything is written to `xtal_1_dminFind` inside the image directory. The
directory and file names are the ones that `summary-rename-dir` would have
written with the label `<limit>A`, so the two methods give matching output.

```text
xtal_1_dminFind/
  dminFind_summary.txt
  xtal_1_2.00A_xds/
  xtal_1_1.90A_xds/
  ...
  xtalaimlessRun1_2.00A_Summary.txt
  xtalaimlessRun1_1.90A_Summary.txt
  ...
```

Read the table when the summary job has finished.

```bash
cat /path/to/xtal/xtal_1_dminFind/dminFind_summary.txt
```

```text
Resolution limit search for run 1 of xtal
Rmeas, I/sd(I), CC(1/2), and completeness are for the outer shell.
Multiplicity is for all data. AimlessEst is the limit that AIMLESS
estimates for that test from CC(1/2) of the half data sets.

Dmin(A)   Status      Rmeas   I/sd(I)   CC(1/2)  Compl(%)      Mult  AimlessEst
2.00      ok          0.412       5.8     0.932      99.8       6.5       2.00A
1.90      ok          0.561       4.1     0.884      99.7       6.5       1.90A
1.80      ok          0.790       2.8     0.791      99.7       6.5       1.80A
1.70      ok          1.184       1.7     0.612      99.5       6.4       1.70A
1.60      ok          1.920       0.9     0.341      98.9       6.4       1.60A
1.50      ok          3.310       0.4     0.118      97.2       6.3       1.57A

Suggested limit: 1.60 A. This is the highest resolution tested
whose outer shell has a CC(1/2) of at least 0.30.
```

The numbers in this table are invented to show the layout. They are not from
a real crystal.

### How to read the suggestion

- The suggested limit is the highest resolution tested whose outer shell has
  a CC(1/2) of at least 0.30. Change the threshold with `CC_MIN`.
- The suggestion uses CC(1/2) alone. In the example, I/sd(I) is 0.9 at
  1.60 A, so a stricter user would choose 1.70 A. Read the other columns
  before you accept the suggestion.
- When the suggested limit is the highest resolution in the search, the
  script says that the true limit may lie beyond it. Repeat the search with a
  higher end limit.
- When no test passes, the script says so. Repeat the search at lower
  resolution.
- A test that fails is marked `failed`, and the table is still written.

### Refine the search

A coarse search followed by a fine one costs little, because the tests run
in parallel. After the coarse search above points to the region between 1.70
and 1.60 A, search that region in steps of 0.02 A.

```bash
./oneRunDminFind.sh xtal 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1 1.70 1.60 0.02
```

The new tests are added to the same `xtal_1_dminFind` directory, and the
table is rewritten for the new series. A limit that is tested a second time
replaces the earlier result, which is kept once with the suffix `_old`.

### Settings

Place these before the command.

```bash
MAXPAR=3 CC_MIN=0.50 ./oneRunDminFind.sh xtal 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1 2.00 1.50 5
```

| Variable     | Description                                              | Default                 |
|:-------------|:---------------------------------------------------------|:------------------------|
| `PARTITION`  | Partition for the tests                                  | `32gb_20core`           |
| `CPUS`       | Cores per test                                           | `20`                    |
| `MEM`        | Memory per test                                          | `28G`                   |
| `TIME`       | Time limit per test                                      | `04:00:00`              |
| `MAXPAR`     | Most tests to run at once, where 0 means all             | `0`                     |
| `FRIEDEL`    | `true` merges the Bijvoet pairs, `false` keeps them separate | `true`              |
| `LAST`       | Last image to process                                    | all images              |
| `CC_MIN`     | Lowest acceptable CC(1/2) in the outer shell             | `0.30`                  |
| `OUTDIR`     | Name of the output directory                             | `<stem>_<run>_dminFind` |
| `XDS_MODULE` | Module that supplies XDS                                 | `XDS/20260616`          |
| `DURIN_MODULE` | Module that supplies the Durin plugin for XDS          | `durin/2026.08-GCCcore-14.3.0` |
| `CCP4_MODULE` | Module that supplies CCP4                               | `ccp4/9.0.005`          |

### How the tests stay apart

`autoxds` always writes to `<stem>_<run>_xds` in the directory where it runs,
so parallel tests of one run would overwrite one another. Each test therefore
works in its own temporary directory that holds links to the images. When
the test ends, its output is moved to `<stem>_<run>_<limit>A_xds` and the
temporary directory is removed. The images are never copied, and the image
directory itself gains no `<stem>_<run>_xds` directory.

## Choosing the limit with your own criteria

The suggestion of `oneRunDminFind.sh` uses one criterion, a CC(1/2) of at
least 0.30 in the outer shell. That is a common recommendation, but not the
only one. Many crystallographers require a mean I/sigma(I) of at least 1.5 or
2.0, and some require both. `oneRunDminSelect.sh` applies whichever criteria
you state.

```text
sbatch oneRunDminSelect.sh folder model criteria
```

| Argument   | Meaning                                                              |
|:-----------|:---------------------------------------------------------------------|
| `folder`   | Folder written by `oneRunDminFind.sh`, which holds the subfolders with the results |
| `model`    | Name of an Ollama model, for example `llama3.1:8b`                   |
| `criteria` | Your criteria, in plain English or in the structured form            |

```bash
sbatch oneRunDminSelect.sh /path/to/xtal/xtal_1_dminFind llama3.1:8b 'I over sigma of at least 2 in the outer shell'
```

```bash
sbatch oneRunDminSelect.sh /path/to/xtal/xtal_1_dminFind llama3.1:8b 'CC half at least 0.3 and I over sigma at least 1.5'
```

### What the job does

1. It loads the Ollama module and starts a private Ollama server on a free
   port of the node. The server is stopped when the job ends.
2. It checks that the model is installed.
3. It gives the model the `dmin-select` skill and your criteria, and asks for
   the criteria in a structured form.
4. The program `dmin_select.py` checks that reply. It rejects a statistic
   that does not exist and a threshold outside a sensible range.
5. The program reads the AIMLESS summary table of every test, applies the
   criteria, and selects the test that meets all of them at the highest
   resolution.
6. It asks the model for a short commentary, and it discards the commentary
   if it contains a number that is not in the data.

The model never reads a table and never makes the selection. This division
matters, because a language model can misread or invent a number, and the
choice of a resolution limit should not rest on that.

### The selection rule

- A test is usable when it has a summary table. A test that failed in
  `autoxds` is never selected.
- A test passes when it meets every criterion.
- Among the tests that pass, the one at the highest resolution is selected.
- When no test passes, no limit is selected. The report names the test that
  misses by the least, and the job ends with a failed status.

### The report

The job writes `dminSelect_report.txt` and `dminSelect_report.json` in the
folder, and it prints the report in the job log.

```text
Selection of the high-resolution limit
Folder: /path/to/xtal/xtal_1_dminFind

Criteria (interpreted by the model llama3.1:8b from: I over sigma of at least 2 in the outer shell):
  1. I/sd(I) >= 2 in the outer shell

The statistics are for the outer shell, except Mult, which is for all data.
Test(A)  Dmin(A)  Status   CC(1/2)  I/sd(I)    Rmeas  Compl(%)    Mult  Criteria
2.00     2.00     ok         0.932      5.8    0.412      99.8     6.5  all met
1.90     1.90     ok         0.884      4.1    0.561      99.7     6.5  all met
1.80     1.80     ok         0.791      2.8    0.790      99.7     6.5  all met
1.70     1.70     ok         0.612      1.7    1.184      99.5     6.4  fails I/sd(I)
1.60     1.60     ok         0.341      0.9    1.920      98.9     6.4  fails I/sd(I)
1.50     1.50     ok         0.118      0.4    3.310      97.2     6.3  fails I/sd(I)

Result: 1.80 A. This is the highest resolution tested that meets every criterion.
```

The numbers in this report are invented to show the layout.

With the same invented data, the three common criteria give three different
limits, which is why the choice is left to you.

| Criterion                              | Selected limit |
|:---------------------------------------|:---------------|
| CC(1/2) of at least 0.30               | 1.60 A         |
| I/sigma(I) of at least 1.5             | 1.70 A         |
| I/sigma(I) of at least 2.0             | 1.80 A         |

### Check the interpretation

The first lines of the report state the criteria as they were applied. Read
them every time. If the model misread your words, the selection answers a
question that you did not ask. Restate the criteria, or use the structured
form, which is read without the model.

### The structured form

```bash
sbatch oneRunDminSelect.sh /path/to/xtal/xtal_1_dminFind llama3.1:8b 'cc_half >= 0.30, i_over_sigma >= 1.5'
```

| Statistic       | Meaning                  | A bare threshold means |
|:----------------|:-------------------------|:-----------------------|
| `cc_half`       | CC(1/2)                  | at least               |
| `i_over_sigma`  | Mean I/sigma(I)          | at least               |
| `completeness`  | Completeness in percent  | at least               |
| `multiplicity`  | Multiplicity             | at least               |
| `rmeas`         | Rmeas                    | at most                |
| `rpim`          | Rpim                     | at most                |
| `rmerge`        | Rmerge                   | at most                |

- Separate the criteria with commas or with the word `and`.
- The operators are `>=`, `<=`, `>`, `<`, and `=`.
- Each criterion refers to the outer shell. Add `(overall)` or `(inner)` to
  refer to all data or to the inner shell.
- Common spellings are understood, such as `CC1/2`, `CC_{1/2}`, `I/sig`, and
  `I/sigma(I)`.

Structured criteria need neither a model nor a job. You can run the program
on a login node in a second.

```bash
python3 ~/autoxds-slurm/skills/dmin-select/dmin_select.py /path/to/xtal/xtal_1_dminFind --criteria 'i_over_sigma >= 2.0'
```

### Settings

Pass these with `sbatch --export=ALL,NAME=value`.

| Variable        | Description                                                | Default            |
|:----------------|:-----------------------------------------------------------|:-------------------|
| `OLLAMA_MODULE` | Module that supplies Ollama                                | `ollama`           |
| `OLLAMA_MODELS` | Directory that holds the models                            | set by the module  |
| `AUTOXDS_SLURM` | Directory of this repository                               | `~/autoxds-slurm`  |
| `COMMENTARY`    | Set to `no` to skip the commentary                         | `yes`              |
| `PULL`          | Set to `yes` to download a missing model from the compute node | `no`           |

### Notes on the selection

- The model must be installed before the job runs. When it is missing, the
  job lists the installed models and stops.
- A small model is enough, because its task is a short piece of text.
- The selection is among the limits that were tested. For a finer answer,
  repeat the search with a smaller increment around the selected limit.
- When the selected limit is the highest resolution in the search, the
  report says that the true limit may lie beyond it.
- The report also shows the limits that AIMLESS itself estimated, for
  comparison.

## Which method to use

| Situation                                              | Method                        |
|:-------------------------------------------------------|:------------------------------|
| You do not know the range, and want to feel your way   | Iterative, with `oneRunCL.sh` |
| You know the range, and want every limit in it         | `oneRunDminFind.sh`           |
| The cluster is busy and nodes are scarce               | Iterative, or set `MAXPAR`    |
| You want one table that compares all of the tests      | `oneRunDminFind.sh`           |
| You prefer I/sigma, or several criteria, to CC(1/2)    | `oneRunDminFind.sh`, then `oneRunDminSelect.sh` |

A search of 6 limits takes about as long as one run with `oneRunDminFind.sh`
and 6 times as long with the iterative method.

## After you have the limit

Use the chosen limit as the `highres` argument of `cumulativeNruns.sh` or
`parallelNruns.sh` to process all of the runs.

```bash
./parallelNruns.sh xtal 1.60 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 8
```

The limit of one run is a starting point. Merged data from many runs have a
higher multiplicity and often support a slightly higher resolution, so check
the outer shell of the merged data as well.
