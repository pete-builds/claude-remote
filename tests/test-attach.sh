#!/usr/bin/env bash
# Tests claude-remote's attach_cmd: the tmux client on the remote host must be
# forced to UTF-8 (otherwise tmux draws icons and box corners as "_") and must
# get RGB when the local terminal has truecolor (otherwise Claude's grays
# flatten). Seen from a Linux terminal whose ssh does not forward LANG.
# The remote string is also run through sh with a stub tmux, to prove it
# parses and that LANG reaches tmux even when the remote shell has none.
# Run: bash tests/test-attach.sh   (exit 0 = all pass)
#
# shellcheck disable=SC2016,SC2034,SC2329
set -uo pipefail
T=$(mktemp -d "${TMPDIR:-/tmp}/claude-remote-at.XXXXXX")
trap 'rm -rf "$T"' EXIT
SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/bin/claude-remote"
eval "$(awk '/^attach_cmd\(\) \{/,/^\}/' "$SCRIPT")"
SESSION=main; WORKDIR='$HOME/work'; AGENT_BIN='$HOME/.local/bin/claude'
printf '#!/bin/sh\nprintf "LANG=%%s\\n" "$LANG" > "%s/out"\nprintf "%%s\\n" "$@" >> "%s/out"\n' "$T" "$T" > "$T/tmux"
chmod +x "$T/tmux"; TMUX_BIN="$T/tmux"
pass=0; fail=0
check() { if eval "$2"; then echo "PASS $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi; }
run_remote() { env -u LANG -u LC_ALL HOME=/home/x sh -c "$1"; }

COLORTERM=truecolor; c=$(attach_cmd " --resume")
run_remote "$c"
check "A forces UTF-8 client"       'grep -qx -- -u "$T/out"'
check "A passes RGB on truecolor"   'grep -qx -- RGB "$T/out"'
check "A sets LANG when remote has none" 'grep -qx "LANG=en_US.UTF-8" "$T/out"'
check "A expands workdir remotely"  'grep -qx /home/x/work "$T/out"'
check "A keeps claude args"         'grep -qx "/home/x/.local/bin/claude --resume" "$T/out"'

COLORTERM=; c=$(attach_cmd "")
env LANG=de_DE.UTF-8 sh -c "$c"
check "B no RGB without truecolor"  '! grep -qx RGB "$T/out" && grep -qx -- -u "$T/out"'
check "B keeps an existing LANG"    'grep -qx "LANG=de_DE.UTF-8" "$T/out"'

# Control: the pre-fix command string must fail check A, or the check proves nothing.
old="$TMUX_BIN new-session -A -s 'main' -c \"\$HOME/x\" \"claude\""
run_remote "$old"
check "C control: old command lacks -u" '! grep -qx -- -u "$T/out"'
echo "pass=$pass fail=$fail"; [ "$fail" = 0 ]
