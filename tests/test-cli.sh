#!/usr/bin/env bash
# Tests claude-remote's argument handling and config precedence without any
# network: ssh is replaced by a stub on PATH that logs the host it was asked
# for and answers only for hosts listed in $T/up.
# Run: bash tests/test-cli.sh   (exit 0 = all pass)
#
# shellcheck disable=SC2016
set -uo pipefail
T=$(mktemp -d "${TMPDIR:-/tmp}/claude-remote-cli.XXXXXX")
trap 'rm -rf "$T"' EXIT
BIN="$(cd "$(dirname "$0")/.." && pwd)/bin"
mkdir -p "$T/stub" "$T/home/.config/claude-remote"
cat > "$T/stub/ssh" <<'STUB'
#!/bin/sh
# Find the host: the first argument that is not an option or an option value.
host=""; skip=""
for a in "$@"; do
  if [ -n "$skip" ]; then skip=""; continue; fi
  case "$a" in -o|-p|-i|-J) skip=1 ;; -*) ;; *) host="$a"; break ;; esac
done
echo "$host" >> "$STUB_LOG"
grep -qx "$host" "$STUB_UP" || exit 255
case "$*" in *"command -v"*) echo "/usr/bin/fake" ;; esac
exit 0
STUB
chmod +x "$T/stub/ssh"
export PATH="$T/stub:$PATH" HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" \
  STUB_LOG="$T/log" STUB_UP="$T/up"
unset CLAUDE_REMOTE_HOST CLAUDE_REMOTE_FALLBACK CLAUDE_REMOTE_SESSION CLAUDE_REMOTE_BIN \
  CLAUDE_REMOTE_AGENT CLAUDE_REMOTE_NAME CODEX_REMOTE_HOST CODEX_REMOTE_BIN CODEX_REMOTE_SESSION
pass=0; fail=0
check() { if eval "$2"; then echo "PASS $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi; }
cr() { "$BIN/claude-remote" "$@" >"$T/out" 2>&1; echo $? > "$T/rc"; }
rc() { cat "$T/rc"; }
: > "$T/up"; : > "$T/log"

cr -h
check "bare -h prints help"            '[ "$(rc)" = 0 ] && grep -q "^usage:" "$T/out"'
cr list
check "no host configured is an error" '[ "$(rc)" = 1 ] && grep -q "no remote host configured" "$T/out"'
cr -s 'bad;name' list
check "unsafe session name refused"    '[ "$(rc)" = 2 ] && [ ! -s "$T/log" ]'

printf 'host=homebox\nfallback_host=jumpbox\n' > "$T/home/.config/claude-remote/config"
echo jumpbox > "$T/up"; : > "$T/log"
cr status
check "falls back when direct is down" 'grep -q "reachable via jumpbox" "$T/out"'
check "tried direct first"             '[ "$(head -1 "$T/log")" = homebox ]'

: > "$T/log"; CLAUDE_REMOTE_FALLBACK='' cr status
check "empty env disables fallback"    'grep -q UNREACHABLE "$T/out" && ! grep -q jumpbox "$T/log"'

: > "$T/log"; cr status -h otherbox
check "explicit -h skips the fallback" 'grep -q UNREACHABLE "$T/out" && ! grep -q jumpbox "$T/log"'

echo homebox > "$T/up"; : > "$T/log"; CLAUDE_REMOTE_HOST=envbox cr status
check "env var beats config file"      '[ "$(head -1 "$T/log")" = envbox ]'

# codex-remote must not inherit claude_bin, and must use its own session.
printf 'host=homebox\nclaude_bin=/opt/claude\n' > "$T/home/.config/claude-remote/config"
"$BIN/codex-remote" help > "$T/out" 2>&1
check "codex-remote names itself"      'grep -q "^codex-remote: run codex" "$T/out"'
check "codex-remote session default"   'grep -q "session=codex-main" "$T/out"'
"$BIN/codex-remote" doctor > "$T/out" 2>&1
check "codex ignores claude_bin"       'grep -q "remote codex" "$T/out" && ! grep -q /opt/claude "$T/out"'

# Control: the stub must be able to fail, or the fallback checks prove nothing.
: > "$T/up"; cr status
check "control: all hosts down"        'grep -q UNREACHABLE "$T/out"'
echo "pass=$pass fail=$fail"; [ "$fail" = 0 ]
