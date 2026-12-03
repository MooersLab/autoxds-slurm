---
name: dmin-select
description: Choose the high-resolution limit of a diffraction data set from the results of a oneRunDminFind.sh job array, using the resolution criteria that the user states (for example CC(1/2) >= 0.30 or I/sigma >= 2).
---

# Select the high-resolution limit from a resolution search

## Purpose

`oneRunDminFind.sh` processes one run of diffraction images several times,
each time with a different high-resolution limit. This skill reads those
results and selects the test that meets every resolution criterion of the
user at the highest resolution.

Crystallographers disagree on the criterion. Some require a CC(1/2) of at
least 0.30 in the outer shell. Others require a mean I/sigma(I) of at least
1.5 or 2.0. The user states the criteria, and the skill applies them. Never
replace the criteria of the user with your own preference.

## The one rule that matters

Do not read, compare, or compute the statistics yourself. The program
`dmin_select.py`, which sits beside this file, reads the tables, applies the
criteria, and makes the selection. Your work is to state the criteria in the
structured form, to run the program, and to report what it found.

## Input

A folder written by `oneRunDminFind.sh`, usually named
`<stem>_<run>_dminFind`. It holds, for each limit that was tested:

- a subfolder named `<stem>_<run>_<limit>A_xds` with the `autoxds` output, and
- a file named `<stem>aimlessRun<run>_<limit>A_Summary.txt` with the AIMLESS
  summary table.

Subfolders that end in `_old` are earlier results and are ignored.

## Interpreting the criteria

Turn what the user wrote into a list of criteria. Each criterion has four
parts.

| Part        | Allowed values                                                              |
|:------------|:----------------------------------------------------------------------------|
| `statistic` | `cc_half`, `i_over_sigma`, `completeness`, `multiplicity`, `rmeas`, `rpim`, `rmerge` |
| `operator`  | `>=`, `<=`, `>`, `<`                                                        |
| `value`     | A number                                                                    |
| `shell`     | `outer`, `overall`, `inner`                                                 |

Follow these rules.

1. Use `outer` when the user names no shell. Resolution criteria refer to the
   outer shell unless the user says otherwise.
2. A larger value is better for `cc_half`, `i_over_sigma`, `completeness`, and
   `multiplicity`. A bare threshold for one of these means "at least", so use
   `>=`. "CC(1/2) of 0.3" becomes `cc_half >= 0.30`.
3. A smaller value is better for `rmeas`, `rpim`, and `rmerge`. A bare
   threshold for one of these means "at most", so use `<=`.
4. Completeness is a percentage. "95 percent complete" is the value `95`.
5. Use these names for the common spellings.

   | The user writes                                  | Statistic       |
   |:-------------------------------------------------|:----------------|
   | CC1/2, CC(1/2), CC half, half-set correlation    | `cc_half`       |
   | I/sigma, I/sig, I/sigI, I over sigma, signal to noise | `i_over_sigma` |
   | completeness                                     | `completeness`  |
   | multiplicity, redundancy                         | `multiplicity`  |
   | Rmeas, R-meas                                    | `rmeas`         |
   | Rpim, R-pim                                      | `rpim`          |
   | Rmerge, Rsym                                     | `rmerge`        |

6. Several criteria must all be met. "CC(1/2) above 0.3 and I/sigma above
   1.5" is two criteria.
7. Do not add a criterion that the user did not ask for. Do not drop one that
   the user did ask for.
8. If the user gives no criteria, use `cc_half >= 0.30` in the outer shell,
   and say that this default was used.
9. If a criterion cannot be expressed with the statistics above, say so and
   ask the user to restate it. Do not guess.

Examples:

| The user writes                                         | Structured form                                   |
|:--------------------------------------------------------|:--------------------------------------------------|
| CC1/2 = 0.30                                            | `cc_half >= 0.30`                                 |
| I/sig of 2                                              | `i_over_sigma >= 2.0`                             |
| CC half at least 0.3 and I over sigma at least 1.5      | `cc_half >= 0.30, i_over_sigma >= 1.5`            |
| I/sigma above 2 with the outer shell 90 percent complete | `i_over_sigma > 2.0, completeness >= 90`         |
| Rpim of at most 0.5 and overall completeness of 98      | `rpim <= 0.5, completeness >= 98 (overall)`       |

## Running the selection

Run the program with the folder and the structured criteria.

```bash
python3 dmin_select.py <folder> --criteria "cc_half >= 0.30, i_over_sigma >= 1.5"
```

The program applies this rule.

1. A test is usable when it has a summary table. A test that failed in
   `autoxds` is listed as failed and is never selected.
2. A test passes when it meets every criterion.
3. Among the tests that pass, the one at the highest resolution is selected.
   The highest resolution is the smallest limit in Angstroms.
4. When no test passes, no limit is selected. The program names the test that
   misses the criteria by the least, and it exits with status 1.

The program writes `dminSelect_report.txt` and `dminSelect_report.json` in
the folder.

## Reporting the result

Report these items, taken from the output of the program.

1. The criteria as they were applied, so that the user can check the
   interpretation.
2. The selected limit, or the statement that no test meets the criteria.
3. The table of the tests.
4. The notes of the program. The most important one says that the selected
   limit is the highest resolution in the search. The true limit may then lie
   beyond it, and the search should be repeated with a higher end limit.

## Writing the commentary

When you are asked for a commentary, keep to these rules.

- The selection was made by the program and is final. Do not change it and
  do not suggest a different limit.
- Use only numbers that appear in the data that you were given. Do not round
  them differently, and do not compute new ones.
- Say which criterion stops the next higher resolution from being selected.
- Mention the notes of the program when there are any.
- Do not judge whether the criteria of the user are right. They are the
  choice of the user.
- Write plain sentences without lists or headings, in at most 120 words.

## Limits of this skill

- The selection rests on one run. Merged data from several runs have a higher
  multiplicity and may support a higher resolution.
- The statistics of the outer shell depend on how AIMLESS divides the data
  into shells.
- The skill selects among the limits that were tested. It does not
  interpolate between them. For a finer answer, repeat the search with a
  smaller increment around the selected limit.
