# Put the commands on PATH from a clone of this repo (no plugin needed).
# Run once; ~/.local/bin must be on PATH.
#
#   ln -sf "$PWD/bin/claude-remote" ~/.local/bin/claude-remote
#   ln -sf "$PWD/bin/codex-remote"  ~/.local/bin/codex-remote
#
# Optional short aliases for ~/.zshrc or ~/.bashrc:

# >>> claude-remote >>>
alias cr='claude-remote'                  # attach or create 'main'
alias crs='claude-remote status'          # route taken, uptime, sessions
alias crl='claude-remote list'
alias crn='claude-remote -s'              # crn <name>: a second named session
alias cx='codex-remote'
# <<< claude-remote <<<
