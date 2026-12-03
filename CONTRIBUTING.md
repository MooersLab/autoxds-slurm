# Contributing to autoxds-slurm

Thank you for considering a contribution to **autoxds-slurm**!
The following guidelines help keep the process smooth for everyone.

## Reporting bugs

If you find a bug, please open an issue in the
[issue tracker](https://github.com/MooersLab/autoxds-slurm/issues/new).

Include:

- A clear, descriptive title.
- Steps to reproduce the problem, including the full command line.
- Expected and actual behavior.
- The relevant lines of the job log (`.out` and `.err` files).
- Your environment (cluster, SLURM version, Bash version, XDS version, and
  CCP4 version).

## Suggesting features

Feature ideas are welcome. Please open an issue in the
[issue tracker](https://github.com/MooersLab/autoxds-slurm/issues/new).

Describe the problem you want to solve, your proposed solution,
and any alternatives you considered.

## Development setup

1. Fork and clone the repository:

   ```bash
   git clone https://github.com/<your-fork>/autoxds-slurm.git
   cd autoxds-slurm
   ```

2. Install the development tools. The scripts need only Bash. ShellCheck is
   used for linting, and Graphviz is needed only to redraw the flowcharts:

   ```bash
   # macOS
   brew install shellcheck graphviz
   pip install graphviz
   ```

3. Run the tests. They need neither SLURM, XDS, nor CCP4:

   ```bash
   bash tests/run_tests.sh
   ```

## Pull request process

1. Create a feature branch from `main`:

   ```bash
   git checkout -b feature/your-feature-name
   ```

2. Make your changes in small, focused commits.

3. Write or update tests in `tests/run_tests.sh` to cover your changes.

4. Run the full test suite and confirm it passes.

5. Update `README.md` and `docs/reference.md` when you change an argument,
   an environment variable, an output file, or an exit code.

6. Push your branch and open a pull request against `main`.

7. Wait for a maintainer review. Address any feedback promptly.

## Commit message conventions

Use the following format:

```
<type>: <short summary>

<optional body explaining the "why">
```

Types: `feat`, `fix`, `docs`, `style`, `refactor`, `test`, `chore`.

## Code style

- Follow the existing code style in the repository.
- Use two spaces for indentation and quote every variable expansion. The
  cell is the one exception, because it must split into six words.
- Use only straight ASCII quotes in the scripts.
- Keep the scripts free of constructs that bash 3.2 lacks, such as
  associative arrays, `mapfile`, `wait -n`, and `${name,,}`. macOS ships
  bash 3.2.
- Run the linter before submitting:

  ```bash
  shellcheck cumulativeNruns.sh parallelNruns.sh oneRunDminFind.sh oneRunDminSelect.sh mac/sbatch examples/*.sh tests/run_tests.sh
  ```

## Code of conduct

Be respectful and constructive in all project spaces. Please report
unacceptable behavior to blaine-mooers@ou.edu.
