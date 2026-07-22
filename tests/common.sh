# shellcheck shell=bash
HARNESS="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
REPO=/home/canadiangamer/gum
WORK="$HARNESS/work-${TEST_NAME:?set TEST_NAME before sourcing common.sh}"
rm -rf "$WORK"; mkdir -p "$WORK"

export CALLS="$WORK/calls.log"
export GUM_QUEUE="$WORK/queue"
export POPLOG="$WORK/pops.log"
export CAPTURE_DIR="$WORK"
export PATH="$HARNESS/bin:$PATH"
: > "$CALLS"; : > "$GUM_QUEUE"; : > "$POPLOG"

q() { printf '%s\n' "$@" >> "$GUM_QUEUE"; }
reset_logs() { : > "$CALLS"; : > "$GUM_QUEUE"; : > "$POPLOG"; }

PASS=0; FAIL=0
ok()  { echo "  PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "  FAIL: $1"; FAIL=$((FAIL+1)); }
assert_eq() { # name got want
  if [[ $2 == "$3" ]]; then ok "$1"; else bad "$1 — got=${2@Q} want=${3@Q}"; fi
}
assert_contains() { # name haystack needle
  if [[ $2 == *"$3"* ]]; then ok "$1"; else bad "$1 — ${3@Q} not found"; fi
}
assert_not_contains() {
  if [[ $2 != *"$3"* ]]; then ok "$1"; else bad "$1 — unexpectedly found ${3@Q}"; fi
}
assert_file_has() { # name file fixed-string
  if grep -qF -- "$3" "$2" 2>/dev/null; then ok "$1"; else bad "$1 — ${3@Q} not in $2"; fi
}
assert_rc() { # name got want
  if [[ $2 -eq $3 ]]; then ok "$1"; else bad "$1 — rc=$2 want=$3"; fi
}
finish() { echo "== $TEST_NAME: $PASS passed, $FAIL failed =="; exit "$((FAIL > 0))"; }
