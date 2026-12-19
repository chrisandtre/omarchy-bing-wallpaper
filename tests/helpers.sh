# shellcheck shell=bash
#
# helpers.sh -- the few assertions the tests need. Sourced by every
# tests/test-*.sh; prints one TAP-style line per check and a summary, and
# t_done exits non-zero when a check failed.
#
#   t_ok    DESC CMD...               CMD succeeds
#   t_not   DESC CMD...               CMD fails
#   t_eq    DESC EXPECTED ACTUAL      strings are equal
#   t_match DESC REGEX ACTUAL         ACTUAL matches the extended regex
#   t_near  DESC EXPECTED ACTUAL TOL  numbers within TOL of each other
#   t_skip  DESC REASON               a check that cannot run here
#   t_todo  REASON                    the next check is a known cosmetic
#                                     bug: its failure is reported but does
#                                     not fail the suite (and a pass says
#                                     so). Never for a privacy or a README
#                                     promise: those must fail the run.
#   t_tmpdir                          a private scratch directory in $T_TMP
#
# Exit status 77 from a test file means "skipped as a whole" (tests/run.sh).

# No `set -u` or `set -e`: the libraries under test are written for the plain
# bash the plugin runs them in.
export LC_ALL=C LC_NUMERIC=C

# shellcheck disable=SC2034  # used by the test files that source this
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
T_NAME=$(basename "$0" .sh)
T_N=0 T_PASS=0 T_FAIL=0 T_SKIP=0 T_XFAIL=0 T_XPASS=0
T_TODO=""
T_TMP=""

# A private scratch directory in $T_TMP, removed when the test exits:
#
#   t_tmpdir; T=$T_TMP
#
# It sets the EXIT trap, so it has to run in the test's own shell. Never as
# T=$(t_tmpdir): a command substitution is a subshell, whose exit would fire
# the trap and delete the directory straight away.
t_tmpdir() {
  [[ -n $T_TMP ]] && return 0
  if (( BASH_SUBSHELL )); then
    echo "Bail out! t_tmpdir must run in the test's own shell, not in a subshell" >&2
    exit 1
  fi
  T_TMP=$(mktemp -d "${TMPDIR:-/tmp}/bing-test.XXXXXX") || T_TMP=""
  if [[ -z $T_TMP || ! -d $T_TMP || -L $T_TMP || ! -O $T_TMP ]]; then
    echo "Bail out! no private temp dir"
    exit 1
  fi
  trap 't_cleanup' EXIT
}
t_cleanup() { [[ -n $T_TMP && -d $T_TMP ]] && rm -rf -- "$T_TMP"; }

t_have() { command -v "$1" >/dev/null 2>&1; }

t_todo() { T_TODO="$*"; }

# t_result RC DESC [DIAGNOSTIC...]
t_result() {
  local rc="$1" desc="$2" line
  shift 2
  T_N=$(( T_N + 1 ))
  if [[ -n $T_TODO ]]; then
    if (( rc == 0 )); then
      T_XPASS=$(( T_XPASS + 1 ))
      printf 'ok %d - %s # TODO %s (passes now: remove the t_todo)\n' "$T_N" "$desc" "$T_TODO"
    else
      T_XFAIL=$(( T_XFAIL + 1 ))
      printf 'not ok %d - %s # TODO %s\n' "$T_N" "$desc" "$T_TODO"
      for line in "$@"; do printf '#   %s\n' "$line"; done
    fi
    T_TODO=""
    return 0
  fi
  if (( rc == 0 )); then
    T_PASS=$(( T_PASS + 1 ))
    printf 'ok %d - %s\n' "$T_N" "$desc"
  else
    T_FAIL=$(( T_FAIL + 1 ))
    printf 'not ok %d - %s\n' "$T_N" "$desc"
    for line in "$@"; do printf '#   %s\n' "$line"; done
  fi
  return 0
}

t_ok() {
  local desc="$1" out rc
  shift
  out=$("$@" 2>&1) && rc=0 || rc=1
  t_result "$rc" "$desc" "command: $*" ${out:+"output: ${out:0:600}"}
}

t_not() {
  local desc="$1" out rc
  shift
  out=$("$@" 2>&1) && rc=1 || rc=0
  t_result "$rc" "$desc" "command (expected to fail): $*" ${out:+"output: ${out:0:600}"}
}

t_eq() {
  local rc=1
  [[ $2 == "$3" ]] && rc=0
  t_result "$rc" "$1" "expected: '$2'" "actual:   '$3'"
}

t_match() {
  local rc=1
  [[ $3 =~ $2 ]] && rc=0
  t_result "$rc" "$1" "expected to match: $2" "actual: '$3'"
}

t_near() {
  local rc=1
  awk -v a="$2" -v b="$3" -v t="$4" 'BEGIN {
    if (b !~ /^-?[0-9]+(\.[0-9]+)?$/) exit 1
    d = a - b; if (d < 0) d = -d; exit !(d <= t) }' && rc=0
  t_result "$rc" "$1" "expected: $2 +/- $4" "actual:   '$3'"
}

t_skip() {
  T_N=$(( T_N + 1 )) T_SKIP=$(( T_SKIP + 1 ))
  printf 'ok %d - %s # SKIP %s\n' "$T_N" "$1" "$2"
}

# Set up an isolated plugin environment inside $1 for tests that source lib/*.sh.
# shellcheck disable=SC2034
t_setup_env() {
  local dir="$1"
  FIXTURES="$ROOT/tests/fixtures"
  PLUGIN_ROOT="$ROOT"
  HOME="$dir/home"
  CONFIG_HOME="$dir/config"
  STATE_HOME="$dir/state"
  XDG_RUNTIME_DIR="$dir/run"
  STATE_DIR="$STATE_HOME/bing-wallpaper"
  STATE_FILE="$STATE_DIR/state.json"
  BACKGROUNDS_DIR="$CONFIG_HOME/omarchy/themes/bing/backgrounds"
  BING_HOST="https://www.bing.com"
  mkdir -p "$HOME" "$CONFIG_HOME" "$STATE_HOME" "$XDG_RUNTIME_DIR" "$STATE_DIR" "$BACKGROUNDS_DIR"
  CURL=$(command -v curl)
  JQ=$(command -v jq)
  HEAD=$(command -v head)
  STAT=$(command -v stat)
  MV=$(command -v mv)
  AWK=$(command -v awk)
  declare -gA SETTINGS=()
  log() { printf '%s\n' "$*" >&2; }
  now_epoch() { date +%s; }
  read_state() { [[ -f $STATE_FILE ]] && "$JQ" -c . "$STATE_FILE" 2>/dev/null || echo '{}'; }
  state_get() { read_state | "$JQ" -r --arg k "$1" '.[$k] | if . == null then empty else tostring end'; }
  write_state() {
    local args=() pair key value filter='.' tmp
    mkdir -p "$STATE_DIR"
    for pair in "$@"; do
      key="${pair%%=*}"; value="${pair#*=}"
      if [[ $value =~ ^(-?[0-9]+|true|false|null)$ ]]; then args+=(--argjson "$key" "$value")
      else args+=(--arg "$key" "$value"); fi
      filter+=" | .[\"$key\"] = \$$key"
    done
    tmp=$(mktemp "$STATE_DIR/state.XXXXXX")
    read_state | "$JQ" "${args[@]}" "$filter" >"$tmp" && "$MV" "$tmp" "$STATE_FILE"
  }
  fetch_bounded() {
    "$CURL" -fsSL --max-time "${4:-20}" "$1" >"$2" 2>/dev/null && [[ -s $2 ]]
  }
}

# Summary line for tests/run.sh, and the exit status.
t_done() {
  printf '# %s: %d passed, %d failed, %d skipped, %d known bugs' "$T_NAME" "$T_PASS" "$T_FAIL" "$T_SKIP" "$T_XFAIL"
  (( T_XPASS )) && printf ', %d known bugs now passing' "$T_XPASS"
  printf '\n'
  (( T_FAIL == 0 ))
  exit $?
}

# Skip the whole file.
t_skip_all() {
  printf '1..0 # SKIP %s\n' "$*"
  exit 77
}
