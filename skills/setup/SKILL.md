---
name: setup
description: Set up or repair claude-remote (the lidless plugin), which keeps a Claude Code session alive on an always-on host so closing your laptop lid cannot kill it. Use for "my session dies when I close my laptop", "keep Claude running when I disconnect", "set up claude-remote", "run Claude on my server", or when claude-remote cannot reach its host. Interviews you about your always-on machine and how it is reachable, writes the config, and then proves a session actually survives a disconnect.
allowed-tools: ["Bash", "Read", "Write", "Edit", "AskUserQuestion"]
---

# claude-remote setup

Your goal is a working `claude-remote` and **proof that it survives a
disconnect**. Configuring it is not the finish line. A config file that looks
right and a config file that works are indistinguishable until you drop the
connection and check.

## The problem this solves

A long Claude Code run dies when the laptop lid closes. On macOS that cannot be
fixed locally without root: lid-close sleep is gated behind `pmset disablesleep`,
and on a managed or work-issued machine the account is often not in the admin
group at all. `caffeinate` does not help, because it asserts
`PreventUserIdleSystemSleep`, which stops *idle* sleep only. Lid close is a
different path and ignores it.

So the session moves off the laptop. It runs in tmux on a host that has no lid
and no battery. Closing the laptop drops SSH; tmux does not care.

## Step 1: is it already set up?

Run `claude-remote doctor` first. It checks each link separately (config, SSH,
remote tmux, remote claude, workdir) so a failure names the actual broken thing.

- All green: skip to Step 5 and verify. Do not re-interview someone who is
  already configured.
- Some lines fail: fix only those. Go to the matching step below.
- Config missing entirely: start at Step 2.

## Step 2: find the always-on host

Ask what they have. Do not assume a homelab, and do not recommend buying
anything. Common answers that all work:

- A desktop or Mac Mini that stays on
- A NAS (Synology, QNAP, Unraid) that can run tmux
- A home server or mini PC
- A cloud VM (EC2, Hetzner, DigitalOcean, Fly)
- A Raspberry Pi

Requirements, in order of how often they are the blocker:

1. SSH reachable with **key** auth, not a password. The script uses
   `BatchMode=yes` and will not prompt, by design: a command that hangs waiting
   for a password is useless from a hook or a detached run.
2. `tmux` installed on it. This is the part that actually survives the
   disconnect.
3. Claude Code installed on it, and authenticated as them.
4. Enough uptime to be worth it. `doctor` warns if the host has a battery,
   because a laptop acting as the remote host has the same problem you are
   trying to escape.

If they have no such machine, say so plainly and stop. This tool has a hard
prerequisite and pretending otherwise wastes their time. Mention clamshell mode
as the local-only alternative: on AC power with an external display attached,
closing the lid does not sleep, and a dummy HDMI plug is enough.

## Step 3: how is it reachable? This is the part that usually breaks

Ask where they will use this from. The answer changes the config:

**Only ever from home, on the same network.** A LAN hostname or IP is fine.
Set `host` and leave `fallback_host` empty. Tell them plainly that it will time
out from a coffee shop, so they are not surprised later.

**From anywhere.** They need one of:

- **Tailscale or a similar mesh VPN** (Tailscale, WireGuard, ZeroTier,
  Netbird). Easiest by far. The host keeps one stable name from everywhere.
  Use the tailnet name as `host` and leave `fallback_host` empty.
- **A VPN back home.** Works, but only while the VPN is connected. Same shape
  as the LAN case.
- **A public SSH endpoint** (a cloud VM, or port-forwarded SSH). Use the public
  name as `host`.
- **Nothing yet.** Recommend Tailscale. It is the least work for this use case
  and needs no port forwarding or firewall change.

**The split case, which is why `fallback_host` exists.** Sometimes the target
host sits on a network segment that is not routable from outside, but a
*different* machine they own is reachable from anywhere and can reach it. Then:

    host=<direct address, works at home>
    fallback_host=<the always-reachable box that can reach it>

`claude-remote` tries direct first and hops through the fallback when direct
times out. At home you get the shorter path; away, it still works. Set the
fallback up in their SSH config as a `ProxyJump` if it is not already;
`examples/ssh_config` in the plugin folder shows the shape. The jump must name
the always-reachable box by an address that works off the LAN (its tailnet
name, say), or the fallback fails exactly where the direct route does.

Confirm key auth actually works before writing any config:

    ssh <host> true

If that fails, fix it now. Every later step depends on it and the failure will
otherwise surface as a confusing timeout.

## Step 4: write the config

Write `~/.config/claude-remote/config` (respect `$XDG_CONFIG_HOME` if set; `examples/config` in the plugin folder is a template).
Shell syntax, sourced by the script:

    host=your-host.example.ts.net
    # fallback_host=
    session=main
    workdir=$HOME/code
    # tmux_bin=
    # claude_bin=

Only `host` is required. Leave `tmux_bin` and `claude_bin` commented out unless
discovery fails: the script probes Homebrew (Apple silicon and Intel), standard
Linux paths, NixOS, and `~/.local/bin`, because a non-interactive SSH gets a
minimal PATH and a bare `command -v` can come back empty on a host where the
binary is installed and on the interactive PATH.

Set `workdir` to the project they actually work in, so attaching lands in the
right directory.

### The optional alias

The plugin already puts `claude-remote` on `$PATH` whenever it is enabled, so
inside Claude Code it just works. An alias is worth adding if they also want it
from a plain terminal with no Claude session running.

Ask before touching their shell config. If yes, append to the right rc file
(`~/.zshrc` for zsh, `~/.bashrc` for bash) using a marked, idempotent block:

    # >>> claude-remote >>>
    alias claude-remote="$CLAUDE_PLUGIN_ROOT/bin/claude-remote"
    # <<< claude-remote <<<

Resolve `$CLAUDE_PLUGIN_ROOT` to its real absolute path when you write it, since
the rc file is read without the plugin loaded. **Check whether the block already
exists before appending**, and replace it rather than adding a second copy.
Tell them the one downside honestly: uninstalling the plugin leaves this alias
pointing at a path that no longer exists, and they remove it by deleting the
marked block.

## Step 5: prove it survives a disconnect

Do not skip this and do not soften it. "Configured successfully" is a claim
about a file. The claim that matters is that work continues after the
connection drops, and those two look identical right up until the moment it
matters.

Start a detached session that writes a timestamp every second, then stop
touching it:

    claude-remote run lidtest 'while true; do date +%s >> /tmp/claude-remote-lidtest.log; sleep 1; done'

Wait at least 20 seconds without holding any connection, then check what it did
while you were gone:

    claude-remote run lidcheck 'true'   # no-op, just re-establishes
    claude-remote list                   # is 'lidtest' still there?

Then count the lines it wrote and report the real numbers:

- session: ALIVE or DEAD
- lines written
- elapsed seconds of continuous work

**A count near the elapsed seconds is the pass.** If the session is gone or the
log is empty, it failed, and the most likely cause is quoting: nested quotes
through ssh to sh to tmux to sh mangle anything with `$()`, quotes, or
redirection, and the failure mode is a session that starts and dies instantly,
which reads a lot like success. That is why `run` ships the command as a remote
script instead of interpolating it.

Clean up when it passes:

    claude-remote kill lidtest

Then confirm the real thing: attach with `claude-remote`, check Claude Code
actually starts on the remote host, and detach with `Ctrl-b d`.

If they use the fallback, prove it too: run `CLAUDE_REMOTE_FALLBACK= claude-remote status`
from off the home network. It must say UNREACHABLE. Then `claude-remote status`
must say "reachable via <fallback>". The first run is the control that shows
the fallback, not some other route, is what carries the connection.

## Optional: clipboard and Codex

- `/copy` inside a remote session sends an OSC 52 escape, which tmux drops by
  default. Offer to add `set -s set-clipboard on` and `set -g allow-passthrough on`
  to the remote `~/.tmux.conf` (`examples/tmux.conf`).
- `codex-remote` is the same command for the OpenAI Codex CLI, in its own
  `codex-main` session. It reads the same config; `codex_bin=` overrides discovery.

Be honest about what you did not test. Dropping the connection is what a lid
close does to a process on another machine, but if you did not physically close
the lid, say so rather than letting silence imply it was covered.

## Daily use, once it works

    claude-remote              attach, creating the session if needed
    claude-remote list         sessions on the host
    claude-remote status       reachability, uptime, whether the host can sleep
    claude-remote doctor       check every link in the chain
    claude-remote kill <name>  end a session
    claude-remote run <n> <c>  start a detached command session

`Ctrl-b d` detaches and leaves it running. Re-running `claude-remote` lands back
in the same session with scrollback intact.
