#!/usr/bin/env bash
# Tests claude-remote's ensure_terminfo: a terminal type the remote host lacks
# (Ghostty's xterm-ghostty) is copied over once, and anything that cannot be
# copied falls back to xterm-256color instead of tmux dying with "missing or
# unsuitable terminal". ssh is replaced by a shim that runs the remote half
# locally against a throwaway HOME, so no host is touched.
# Run: bash tests/test-terminfo.sh   (exit 0 = all pass)
#
# The function under test is eval'd in, so shellcheck cannot see it read HOST,
# SSH_OPTS or XDG_CACHE_HOME, nor call the ssh shim; checks are single-quoted
# on purpose so they expand when run.
# shellcheck disable=SC2016,SC2034,SC2329
set -uo pipefail
T=$(mktemp -d "${TMPDIR:-/tmp}/claude-remote-ti.XXXXXX")
trap 'rm -rf "$T"' EXIT
SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/bin/claude-remote"
# The remote half prefers Homebrew ncurses when present; check with the same one.
RINFOCMP=infocmp
[ -x /opt/homebrew/opt/ncurses/bin/infocmp ] && RINFOCMP=/opt/homebrew/opt/ncurses/bin/infocmp
mkdir -p "$T/local" "$T/remote" "$T/cache"
# A made-up terminal type that exists only on the "local" side.
printf 'xterm-cltest|test entry,\n\tuse=xterm-256color,\n' > "$T/src.ti"
tic -x -o "$T/local" "$T/src.ti" || { echo "setup failed"; exit 1; }
: > "$T/calls"
ssh() { # last argument is the remote command; run it with the fake remote HOME
  echo x >> "$T/calls"; local cmd="${*: -1}"
  env -u TERMINFO HOME="$T/remote" sh -c "$cmd"
}
eval "$(awk '/^ensure_terminfo\(\) \{/,/^\}/' "$SCRIPT")"
NAME=claude-remote; HOST=testhost; SSH_OPTS=""; XDG_CACHE_HOME="$T/cache"
export TERMINFO="$T/local"   # local infocmp finds the test entry here
pass=0; fail=0
calls() { awk 'END { print NR }' "$T/calls"; }
check() { if eval "$2"; then echo "PASS $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi; }

TERM=xterm-cltest; : > "$T/calls"; ensure_terminfo 2>"$T/err"
check "A copies a missing entry"    '[ "$TERM" = xterm-cltest ] && [ "$(calls)" = 1 ]'
check "A remote now has the entry"  'env -u TERMINFO HOME="$T/remote" "$RINFOCMP" xterm-cltest >/dev/null 2>&1'
check "A writes the marker"         '[ -f "$T/cache/claude-remote/terminfo-testhost-xterm-cltest" ]'
: > "$T/calls"; ensure_terminfo
check "B marker skips the ssh call" '[ "$(calls)" = 0 ]'
TERM=xterm-nosuch; : > "$T/calls"; ensure_terminfo 2>"$T/err"
check "C unknown type falls back"   '[ "$TERM" = xterm-256color ] && [ -s "$T/err" ]'
TERM=xterm-256color; : > "$T/calls"; ensure_terminfo
check "D common type: no ssh"       '[ "$(calls)" = 0 ]'
# Control: a remote that cannot install must not be reported as success.
ssh() { echo x >> "$T/calls"; return 1; }
rm -rf "$T/cache"; TERM=xterm-cltest; ensure_terminfo 2>"$T/err"
check "E failed copy falls back"    '[ "$TERM" = xterm-256color ] && [ ! -f "$T/cache/claude-remote/terminfo-testhost-xterm-cltest" ]'
echo "pass=$pass fail=$fail"; [ "$fail" = 0 ]
