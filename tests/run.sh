#!/usr/bin/env bash
# Run every tests/test-*.sh and summarise. No network, nothing outside a
# temporary directory is written. Exit status: 0 when every file passed or was
# skipped, 1 otherwise.
#
#   tests/run.sh            all tests
#   tests/run.sh sun ai     only test-sun.sh and test-ai.sh
#   tests/run.sh -q         print only failing checks and the summary

cd "$(dirname "$0")" || exit 1
quiet=0
want=()
for arg in "$@"; do
  case "$arg" in
    -q | --quiet) quiet=1 ;;
    -h | --help) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) want+=("test-${arg#test-}") ;;
  esac
done

files=()
if (( ${#want[@]} )); then
  for w in "${want[@]}"; do
    f="${w%.sh}.sh"
    [[ -f $f ]] || { echo "no such test: $f" >&2; exit 1; }
    files+=("$f")
  done
else
  files=(test-*.sh)
fi

passed=() failed=() skipped=()
for f in "${files[@]}"; do
  echo "=== ${f%.sh}"
  out=$(bash "$f" 2>&1)
  rc=$?
  if (( quiet )); then
    grep -E '^(not ok|#|1\.\.0)' <<<"$out"
  else
    printf '%s\n' "$out"
  fi
  case $rc in
    0) passed+=("${f%.sh}") ;;
    77) skipped+=("${f%.sh}") ;;
    *) failed+=("${f%.sh}") ;;
  esac
done

echo
echo "passed:  ${#passed[@]}${passed[*]:+ (${passed[*]})}"
(( ${#skipped[@]} )) && echo "skipped: ${#skipped[@]} (${skipped[*]})"
if (( ${#failed[@]} )); then
  echo "FAILED:  ${#failed[@]} (${failed[*]})"
  exit 1
fi
echo "all tests passed"
