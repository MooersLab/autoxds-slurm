# Running the scripts on a Mac

The scripts in this repository were written for a SLURM cluster, but they
also run on a Mac with [autoxds4mac](https://github.com/MooersLab/autoxds4mac).
You do not need to install SLURM. A small stand-in for `sbatch` in the `mac`
folder runs the jobs on the Mac itself.

This page was written before the scripts were run on macOS. The logic is
covered by the test suite, which runs on Linux and imitates a Mac. Run the
tests on your Mac first, as shown in step 3, and report what fails.

## What you need

| Requirement | Notes |
|:------------|:------|
| [autoxds4mac](https://github.com/MooersLab/autoxds4mac) | Follow its README. It installs XDS, CCP4, and the helper scripts `autoxds.sh` and `multiscale.sh`. |
| This repository | Cloned to `~/autoxds-slurm`, or anywhere else. |
| Python 3 | For the tests and for the selection of the resolution limit. |
| [Ollama](https://ollama.com/) | Optional. Only for criteria in plain English in `oneRunDminSelect.sh`. |

## Setup

### 1. Install autoxds4mac

Clone it to `~/software/autoxds4mac`, which is where its README puts it.
Process one data set with `autoxds.sh` alone before you go on, so that you
know that XDS and CCP4 work.

### 2. Put the stand-in for sbatch on your PATH

```bash
git clone https://github.com/MooersLab/autoxds-slurm.git ~/autoxds-slurm
cd ~/autoxds-slurm
chmod +x *.sh mac/sbatch
export PATH="$HOME/autoxds-slurm/mac:$PATH"
```

Add the `export` line to `~/.zshrc` or `~/.bash_profile` to keep it. Do this
only on the Mac. On a cluster, the stand-in would hide the real `sbatch`, so
it refuses to run when it finds a real SLURM.

### 3. Run the tests

```bash
bash tests/run_tests.sh
```

The last line should report that every test passed. The tests use the bash
that comes first on your `PATH`. macOS ships bash 3.2 as `/bin/bash`, and the
scripts are written for it, but that version is where a problem is most
likely to show.

## What happens automatically on a Mac

Each script checks whether it is running on macOS. When it is, the defaults
change as follows, and you need no settings.

| Setting                                         | On Sooner                        | On a Mac                                   |
|:------------------------------------------------|:---------------------------------|:-------------------------------------------|
| `XDS_MODULE`, `DURIN_MODULE`, `CCP4_MODULE`     | The three Sooner modules         | Empty, so no module is loaded              |
| `OLLAMA_MODULE`                                 | `ollama`                         | Empty, so `ollama` is taken from the `PATH` |
| `CCP4_BIN`                                      | Not set                          | `/Applications/ccp4-9.0/ccp4-9/bin`, when it exists |
| `AUTOXDS_HOME`                                  | `~/software/autoxds4sooner`      | `~/software/autoxds4mac`, or `~/software/autoxds` when only that exists |

`AUTOXDS_HOME` is the folder that holds `autoxds.sh`, `multiscale.sh`, and
`autoxdsfiles`. If your clone of autoxds4mac is elsewhere, name it once.

```bash
export AUTOXDS_HOME=/path/to/autoxds4mac
```

XDS itself is found by `autoxds.sh`, which looks in `/usr/local/bin`.

## Running the scripts

With the stand-in on your `PATH`, the commands are those of the
[README](../README.md). The only difference is that a command returns when
the work is done, and not at once.

```bash
cd ~/autoxds-slurm

# One run
sbatch examples/oneRunCL.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1

# Search for the resolution limit
./oneRunDminFind.sh xtal 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1 2.00 1.50 5

# All runs, with a merge after every second run
MERGE_EVERY=2 MERGE_CPUS=1 ./parallelNruns.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 8

# All runs in series, with a merge after each run
sbatch cumulativeNruns.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 8
```

The scripts that are submitted with `sbatch` on the cluster can also be run
with `bash`, because their `#SBATCH` lines are only comments to the shell.
The output then appears in the terminal and not in a log file.

```bash
bash examples/oneRunCL.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1
```

| Script                             | With the stand-in        | Without it        |
|:-----------------------------------|:-------------------------|:------------------|
| The six scripts in `examples`      | `sbatch script.sh ...`   | `bash script.sh ...` |
| `cumulativeNruns.sh`               | `sbatch cumulativeNruns.sh ...` | `bash cumulativeNruns.sh ...` |
| `oneRunDminSelect.sh`              | `sbatch oneRunDminSelect.sh ...` | `bash oneRunDminSelect.sh ...` |
| `parallelNruns.sh`                 | `./parallelNruns.sh ...` | Needs the stand-in |
| `oneRunDminFind.sh`                | `./oneRunDminFind.sh ...` | Needs the stand-in |

### Keep the Mac awake

A long job stops when the Mac sleeps. Put `caffeinate -i` in front of the
command, and save the messages with `tee`.

```bash
caffeinate -i ./parallelNruns.sh xtal 1.50 198 '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 8 2>&1 | tee parallel.log
```

### Where the output goes

The log files are written in the directory where you started the command,
under the names that SLURM would use, such as `parallelNruns_xtal_1001_3.out`.
The job numbers start at 1001 and are kept in `~/.local_sbatch`.

## How the stand-in for sbatch works

`mac/sbatch` reads the same options as the real command and runs the job on
the Mac at once.

| Feature of sbatch               | In the stand-in                                                     |
|:--------------------------------|:--------------------------------------------------------------------|
| `#SBATCH` lines in the script   | Read. Options on the command line win.                              |
| `--array=1-8`, `2,4,8`, `1-8%2` | Each task is run with its `SLURM_ARRAY_TASK_ID`.                    |
| `--cpus-per-task`               | Decides how many tasks run at once.                                 |
| `--output`, `--error`           | Honored, with `%j`, `%A`, `%a`, and `%x` filled in.                 |
| `--export=ALL,NAME=value`       | The variables are passed to the job.                                |
| `--dependency=afterany:ID`      | Met by its nature, because the earlier job has already finished.    |
| `--parsable`                    | Prints only the job number.                                         |
| `--wait`                        | Returns the exit status of the job.                                 |
| `--partition`, `--mem`, `--time`, `--nodes`, `--ntasks` | Ignored.                                    |

There is no queue, so `squeue`, `scancel`, `sacct`, and `seff` do not exist.
Stop a job with Control-C. The scripts still print the hint
`Check progress with: squeue --me`, which does not apply on a Mac.

### How many tasks run at once

The stand-in divides the number of cores of the Mac by `--cpus-per-task`.
The scripts ask for 20 cores for each `autoxds` task, so those run one at a
time on any Mac. That is right, because `autoxds` already gives XDS every
core. The merges ask for 4 cores each by default, so a Mac with 10 cores runs
two merges at once.

| Setting                 | Effect                                                         |
|:------------------------|:---------------------------------------------------------------|
| `MERGE_CPUS=1`          | One core per merge, so a Mac with 10 cores runs 10 merges at once |
| `MERGE_MAXPAR=4`        | At most 4 merges at once                                       |
| `MAXPAR=1`              | At most one `autoxds` task at once, which is already the case  |
| `LOCAL_SBATCH_CORES=6`  | Plan with 6 cores and leave the rest for other work            |
| `LOCAL_SBATCH_MAXPAR=2` | At most 2 tasks at once, whatever the cores allow              |

The stand-in does not watch the memory. Lower the number of tasks at once
when they need much of it.

## Getting the most from the Mac

- Let the `autoxds` tasks run one at a time. Each one uses all of the cores.
- Run the merges in parallel with `MERGE_CPUS=1`. POINTLESS and AIMLESS use
  one core each, and the merges take most of the time when there are many
  runs. This is where a Mac with many cores gains the most.
- For the merge series, `MERGE_EVERY=1` with `parallelNruns.sh` gives the
  same merges as `cumulativeNruns.sh` in far less time.
- One run of large images can need 15 to 30 GB of memory while XDS
  integrates. This figure is an estimate. Close other programs on a Mac with
  32 GB or less.
- Thirty-two runs of 1800 images of 18 MB take about 1 TB of disk.

## Choosing the resolution limit on a Mac

Ollama runs as an ordinary program on a Mac and uses the graphics processor,
so this step is simpler than on the cluster.

When the Ollama application is already running, call the program directly.
It talks to the server of the application on its usual port.

```bash
python3 skills/dmin-select/dmin_select.py /path/to/xtal/xtal_1_dminFind \
  --criteria 'CC half at least 0.3 and I over sigma at least 1.5' --model llama3.1:8b
```

Criteria in the structured form need no model at all.

```bash
python3 skills/dmin-select/dmin_select.py /path/to/xtal/xtal_1_dminFind --criteria 'i_over_sigma >= 2.0'
```

`oneRunDminSelect.sh` also works. It starts its own Ollama server on a free
port, uses it, and stops it, so it does not disturb the application.

```bash
bash oneRunDminSelect.sh /path/to/xtal/xtal_1_dminFind llama3.1:8b 'I over sigma of at least 2'
```

## The iterative search for the resolution limit

On a Mac, `bash examples/oneRunCL.sh` returns only when the run is done, so
it takes the place of `sbatch --wait` in
[resolution-limit.md](resolution-limit.md).

```bash
cd /path/to/xtal
source ~/aimless-summary-table-extraction/summary-rename-dir.sh

for dmin in 2.00 1.80 1.60; do
  bash ~/autoxds-slurm/examples/oneRunCL.sh xtal "$dmin" 198 \
    '114.10 114.10 114.10 90.00 90.00 90.00' /path/to/xtal 1
  summary-rename-dir xtal 1 "${dmin}A"
done
```

## Why not install SLURM on the Mac

SLURM can be built on macOS from its source. That means compiling it and
configuring its controller and node services. On a single Mac it adds a queue
but no computing power, and these scripts do not need a queue. The stand-in
gives them what they use of `sbatch`, which is job arrays, the order of the
jobs, and the log files.

## Troubleshooting

| Symptom                                               | Cause and remedy                                                                 |
|:------------------------------------------------------|:---------------------------------------------------------------------------------|
| `sbatch: command not found`                           | The `mac` folder is not on your `PATH`. See step 2.                              |
| `a real SLURM is installed on this computer`          | The stand-in found `scontrol`. Take the `mac` folder off the `PATH` on a cluster. |
| `autoxds.sh: No such file or directory`               | autoxds4mac is not in `~/software/autoxds4mac`. Set `AUTOXDS_HOME`.              |
| `mtzdmp: command not found`, or the space groups are not compared | CCP4 is not in `/Applications/ccp4-9.0/ccp4-9/bin`. Set `CCP4_BIN`. |
| The job stops overnight                               | The Mac went to sleep. Use `caffeinate -i`.                                      |
| The Mac becomes slow or runs out of memory            | Too many tasks at once. Set `LOCAL_SBATCH_MAXPAR=1`.                             |
| `the model ... is not installed`                      | Download it with `ollama pull <model>`.                                          |
| A syntax error in a script under `/bin/bash`          | A construct that bash 3.2 lacks slipped in. Please report it. Installing a newer bash with Homebrew is a workaround. |
