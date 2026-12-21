#!/bin/bash
# Weekly disk maintenance: APFS-compress ~/src, purge stale toolbox versions.
set -u
LOG="$HOME/.local/share/weekly-disk-maintain.log"
exec >>"$LOG" 2>&1
echo "=== $(date) ==="

# APFS transparent compression of source trees (skips already-compressed files;
# -s 5 = only keep compression when it saves >=5%)
/opt/homebrew/bin/afsctool -c -J4 -T LZFSE -s 5 "$HOME/src"

# Builder Toolbox keeps every superseded tool version until cleaned (no retention setting).
"$HOME/.toolbox/bin/toolbox" clean --max-days 1

# Upgrade uv-tool-installed MCP servers serially here, so concurrent agent
# launches never resolve/unpack (uvx reuses the installed tool for bare names).
/opt/homebrew/bin/mise exec uv -- uv tool upgrade --all

# Package-manager cache hygiene (moved from old broken cron line)
/opt/homebrew/bin/mise exec uv -- uv cache prune
/opt/homebrew/bin/mise prune --yes
/opt/homebrew/bin/brew cleanup

# aim keeps every capability-package snapshot forever (no gc command)
/usr/bin/python3 "$HOME/.local/bin/prune-aim-snapshots.py"

echo "=== done $(date) ==="
