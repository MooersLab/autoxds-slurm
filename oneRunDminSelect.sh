#!/usr/bin/env bash
#SBATCH --job-name=dminSelect
#SBATCH --partition=32gb_20core
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=20
#SBATCH --mem=28G
#SBATCH --time=01:00:00
#SBATCH --output=oneRunDminSelect_%j.out
#SBATCH --error=oneRunDminSelect_%j.err
#
# oneRunDminSelect.sh
#
# Choose the high-resolution limit from the results of oneRunDminFind.sh,
# using your own resolution criteria. The job loads the Ollama module, starts
# a private Ollama server on the node, and runs the dmin-select skill with
# the model that you request.
#
# The model reads your criteria and writes a short commentary. The numbers
# are read, compared, and selected by the program dmin_select.py, never by
# the model.
#
# Usage:
#   sbatch oneRunDminSelect.sh folder model criteria
#
#   folder    folder written by oneRunDminFind.sh, which holds the subfolders
#             with the results of the resolution tests
#   model     Ollama model, for example llama3.1:8b
#   criteria  your resolution criteria, in plain English or in the
#             structured form
#
# Examples:
#   sbatch oneRunDminSelect.sh /path/to/xtal/xtal_1_dminFind llama3.1:8b 'CC half at least 0.3 and I over sigma at least 1.5'
#   sbatch oneRunDminSelect.sh /path/to/xtal/xtal_1_dminFind llama3.1:8b 'i_over_sigma >= 2.0'
#
# Output, in the folder:
#   dminSelect_report.txt    the criteria as applied, the table, and the result
#   dminSelect_report.json   the same result for other programs
#
# Optional settings, passed with sbatch --export=ALL,NAME=value:
#   OLLAMA_MODULE  module that supplies Ollama       (default ollama)
#                  Set it to an empty string to use ollama from your PATH.
#                  On a Mac the default is the empty string.
#   OLLAMA_MODELS  directory that holds the models   (default of the module)
#   AUTOXDS_SLURM  directory of the autoxds-slurm repository
#                  (default ~/autoxds-slurm, or the directory of this script
#                  when it is run directly)
#   COMMENTARY     set to no to skip the commentary  (default yes)
#   PULL           set to yes to download a model that is missing. This needs
#                  network access from the compute node.  (default no)
#
# The selection also works without a model and without SLURM, when the
# criteria are in the structured form:
#   python3 ~/autoxds-slurm/skills/dmin-select/dmin_select.py folder --criteria 'cc_half >= 0.30'

ME=oneRunDminSelect.sh

usage() {
  echo "Usage: sbatch $ME folder model criteria"
  echo "Example: sbatch $ME /path/to/xtal/xtal_1_dminFind llama3.1:8b 'CC half at least 0.3 and I over sigma at least 1.5'"
}

if [ $# -lt 3 ]; then
  echo "$ME: expected a folder, a model, and the criteria, got $# arguments" 1>&2
  usage
  exit 2
fi

folder="$1"
model="$2"
shift 2
# The criteria may arrive as one quoted argument or as separate words,
# because the job launcher on Sooner splits quoted arguments. Join them.
criteria="$*"

if [ ! -d "$folder" ]; then
  echo "$ME: folder $folder not found" 1>&2
  exit 1
fi
folder="$(cd "$folder" && pwd)"

# The repository is found beside this script when the script is run directly,
# as on a Mac. Under SLURM the script is a copy in a spool directory, so the
# default is ~/autoxds-slurm.
script_dir="$(cd "$(dirname "$0")" 2> /dev/null && pwd)"
if [ -z "${AUTOXDS_SLURM:-}" ] && [ -f "$script_dir/skills/dmin-select/dmin_select.py" ]; then
  AUTOXDS_SLURM="$script_dir"
fi
AUTOXDS_SLURM="${AUTOXDS_SLURM:-$HOME/autoxds-slurm}"
skill_dir="$AUTOXDS_SLURM/skills/dmin-select"
if [ ! -f "$skill_dir/SKILL.md" ] || [ ! -f "$skill_dir/dmin_select.py" ]; then
  echo "$ME: the dmin-select skill was not found in $skill_dir" 1>&2
  echo "Set AUTOXDS_SLURM to the directory of the autoxds-slurm repository." 1>&2
  exit 1
fi
if ! command -v python3 > /dev/null 2>&1; then
  echo "$ME: python3 was not found on the PATH" 1>&2
  exit 1
fi

# ---------------------------------------------------------------------------
# Load Ollama
# ---------------------------------------------------------------------------
if [ "$(uname -s)" == "Darwin" ]; then
  # On a Mac, Ollama is installed as a program and not as a module.
  OLLAMA_MODULE="${OLLAMA_MODULE-}"
else
  OLLAMA_MODULE="${OLLAMA_MODULE-ollama}"
fi
if [ -n "$OLLAMA_MODULE" ]; then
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
  if command -v module > /dev/null 2>&1; then
    if ! module load "$OLLAMA_MODULE"; then
      echo "ERROR: module load $OLLAMA_MODULE failed. List the versions with: module avail ollama" 1>&2
      exit 1
    fi
    echo "Loaded module $OLLAMA_MODULE"
  else
    echo "WARNING: the module command was not found, so $OLLAMA_MODULE was not loaded." 1>&2
  fi
fi
if ! command -v ollama > /dev/null 2>&1; then
  echo "$ME: the ollama program was not found. Check OLLAMA_MODULE." 1>&2
  exit 1
fi

# ---------------------------------------------------------------------------
# Start a private Ollama server on a free port of this node
# ---------------------------------------------------------------------------
port="$(python3 -c 'import socket
s = socket.socket()
s.bind(("127.0.0.1", 0))
print(s.getsockname()[1])
s.close()')"
export OLLAMA_HOST="127.0.0.1:${port}"
server_log="$folder/dminSelect_ollama_server.log"

ollama serve > "$server_log" 2>&1 &
server_pid=$!
stop_server() {
  kill "$server_pid" > /dev/null 2>&1
  wait "$server_pid" 2> /dev/null
}
trap stop_server EXIT

echo "Started the Ollama server on $OLLAMA_HOST (process $server_pid) on $(hostname)"
ready=0
for _ in $(seq 1 60); do
  if ollama list > /dev/null 2>&1; then
    ready=1
    break
  fi
  if ! kill -0 "$server_pid" > /dev/null 2>&1; then
    break
  fi
  sleep 1
done
if [ "$ready" -ne 1 ]; then
  echo "$ME: the Ollama server did not start. See $server_log" 1>&2
  exit 1
fi

# ---------------------------------------------------------------------------
# Make sure that the requested model is available
# ---------------------------------------------------------------------------
if ! ollama show "$model" > /dev/null 2>&1; then
  if [ "${PULL:-no}" == "yes" ]; then
    echo "The model $model is not installed. Downloading it."
    if ! ollama pull "$model"; then
      echo "$ME: the model $model could not be downloaded" 1>&2
      exit 1
    fi
  else
    echo "$ME: the model $model is not installed. The installed models are:" 1>&2
    ollama list 1>&2
    echo "Download it on a node with network access with: ollama pull $model" 1>&2
    echo "Or resubmit with --export=ALL,PULL=yes if the compute nodes have network access." 1>&2
    exit 1
  fi
fi
echo "Using the model $model"

# ---------------------------------------------------------------------------
# Run the skill
# ---------------------------------------------------------------------------
options=""
if [ "${COMMENTARY:-yes}" == "no" ]; then
  options="--no-commentary"
fi

echo "Selection started $(date)"
# $options is left unquoted on purpose so that an empty value adds no argument.
python3 "$skill_dir/dmin_select.py" "$folder" \
  --criteria "$criteria" \
  --model "$model" \
  --ollama-host "http://${OLLAMA_HOST}" \
  --skill "$skill_dir/SKILL.md" $options
status=$?
echo "Selection finished $(date) with exit status $status"
exit $status
