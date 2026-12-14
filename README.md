# claude-remote

Closing your laptop lid kills a running Claude Code session. `claude-remote`
moves the session to a machine that has no lid.

It runs Claude Code inside `tmux` on an always-on host (a Mac Mini, a home
server, a NAS, a cloud VM, a Raspberry Pi). Closing the laptop drops the SSH
connection. tmux does not care, the work keeps running, and running the same
command again puts you back in the same session with scrollback intact.

`codex-remote` does the same for the OpenAI Codex CLI.

## Why not just keep the laptop awake

- **`caffeinate` cannot do it.** It stops *idle* sleep. Lid close is a separate
  path in macOS and ignores it.
- **`pmset disablesleep` can, but needs root.** On a work-managed laptop your
  account may not be an admin at all, and then there is no unprivileged way to
  hold the lid open.
- **Clamshell mode works** (AC power plus an external display, or a dummy HDMI
  plug), but only while you stay plugged in at your desk.

So the session does not live on the laptop.

## Install

As a Claude Code plugin (puts both commands on your `PATH` and adds a setup
skill that configures everything and proves it works):

```
/plugin marketplace add pete-builds/claude-remote
/plugin install lidless@lidless
/lidless:setup
```

Or from a clone, with no plugin:

```
git clone https://github.com/pete-builds/claude-remote
cd claude-remote
ln -sf "$PWD/bin/claude-remote" ~/.local/bin/claude-remote
ln -sf "$PWD/bin/codex-remote"  ~/.local/bin/codex-remote
mkdir -p ~/.config/claude-remote && cp examples/config ~/.config/claude-remote/config
```

Then edit `host=` in the config and run `claude-remote doctor`.

## Commands

```
claude-remote                    attach to 'main', or create it
claude-remote -s <name>          attach to (or create) another named session
claude-remote -- --resume        extra args go to claude when a session is created
claude-remote list               sessions on the host
claude-remote status             reachability, route taken, uptime, sessions
claude-remote doctor             check config, ssh, tmux, claude and workdir one by one
claude-remote kill <name>        end a session
claude-remote run <name> <cmd>   start a detached command session (no claude)
claude-remote [cmd] -h <host>    use another host for this run, no fallback
```

`Ctrl-b d` detaches and leaves the session running. `codex-remote` takes the
same commands and defaults to a session named `codex-main`.

Optional short aliases are in [`examples/shell.sh`](examples/shell.sh).

## What you need

1. A machine that stays on, reachable over SSH with **key** auth. The script
   uses `BatchMode=yes` and never prompts for a password, on purpose.
2. `tmux` on that machine.
3. Claude Code (and Codex, for `codex-remote`) installed and logged in there.

The laptop side needs only `bash` (3.2 is fine, so stock macOS works) and `ssh`.

## Configuration

`~/.config/claude-remote/config`, shell syntax. Every key has a
`CLAUDE_REMOTE_*` environment variable that wins over the file.

| Key | Env var | Default | Meaning |
|---|---|---|---|
| `host` | `CLAUDE_REMOTE_HOST` | (required) | SSH target for the always-on machine |
| `fallback_host` | `CLAUDE_REMOTE_FALLBACK` | none | Jump route tried when `host` times out |
| `session` | `CLAUDE_REMOTE_SESSION` | `main` | tmux session name |
| `workdir` | `CLAUDE_REMOTE_WORKDIR` | `$HOME` | Where new sessions start, expanded on the host |
| `tmux_bin` | `CLAUDE_REMOTE_TMUX` | discovered | Remote tmux path |
| `claude_bin` | `CLAUDE_REMOTE_BIN` | discovered | Remote claude path |
| `codex_bin` | `CODEX_REMOTE_BIN` | discovered | Remote codex path, for `codex-remote` |

You should not need the `*_bin` keys. A non-interactive `ssh host cmd` gets a
minimal `PATH`, so the script probes Homebrew (Apple silicon and Intel),
`/usr/bin`, NixOS and `~/.local/bin` itself.

## Reaching the host from anywhere

A LAN address works at home and times out everywhere else. The easy answer is
a mesh VPN like Tailscale on the host, which gives it one name from anywhere.

The split case is what `fallback_host` is for: the host sits on a network you
cannot reach from outside, but another machine you own is reachable from
anywhere and can reach it. Give the host a second SSH alias that jumps through
that machine (`ProxyJump`, see [`examples/ssh_config`](examples/ssh_config)) and
set it as `fallback_host`. `claude-remote` tries direct first and hops only when
direct fails, so at home you get the short path.

`CLAUDE_REMOTE_FALLBACK= claude-remote status` (set but empty) turns the
fallback off for one run. Off-LAN it should then say UNREACHABLE, which proves
the fallback is what was carrying you.

## Things that broke, and what the script does about them

Each of these failed for real before it was handled.

- **A session that dies instantly looks like one that never started.**
  `tmux new-session -c '$HOME/x'` hands tmux a literal `$HOME`. Remote paths go
  through double quotes so the remote shell expands them.
- **Nested quoting mangles commands.** `run` ships the command to the host as a
  small script instead of threading it through ssh, sh, tmux and sh again.
- **Ghostty and kitty kill tmux on connect** ("missing or unsuitable terminal")
  when the host has no terminfo for `xterm-ghostty` or `xterm-kitty`. The script
  copies your local entry over once per host, or falls back to `xterm-256color`.
- **Icons turn into `_` and grays go flat** when ssh does not forward `LANG`
  (many Linux clients do not). The attach forces a UTF-8 tmux client and
  passes RGB when your terminal reports truecolor.
- **`/copy` lands on the wrong machine.** tmux swallows the OSC 52 clipboard
  escape by default. See [`examples/tmux.conf`](examples/tmux.conf).
- **Browser-callback logins never finish remotely.** A tool that redirects to
  `127.0.0.1` after login means the browser's machine, not the host. Use a
  device-code flow where one exists (`gh auth login`, `codex login --device-auth`).

## Tests

```
bash tests/test-attach.sh     # attach command: UTF-8, RGB, LANG, remote expansion
bash tests/test-terminfo.sh   # terminfo copy, cache marker, fallback
bash tests/test-cli.sh        # args, config precedence, fallback routing, codex-remote
```

No network and no real host: ssh and tmux are stubbed. Each suite includes a
control that must fail, so a passing run is not a broken check. CI runs these,
shellcheck and `claude plugin validate`.

## License

MIT
