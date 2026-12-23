#!/bin/bash
# Weekly maintenance: full upgrade.sh run, then disk hygiene.
# Runs from launchd (LaunchAgents/com.sauhsoj.weekly-disk-maintain.plist), whose
# environment is minimal — set PATH explicitly rather than relying on
# com.sauhsoj.env having run first.
set -u
export PATH="/opt/homebrew/bin:/opt/homebrew/sbin:$HOME/.local/share/mise/shims:$HOME/.toolbox/bin:$HOME/.local/bin:$HOME/.cargo/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
LOG="$HOME/.local/share/weekly-disk-maintain.log"
exec >>"$LOG" 2>&1
echo "=== $(date) ==="
df -h /System/Volumes/Data | tail -1

# Upgrade everything bootstrap.sh installed: brew, mise, python/uv tools
# (incl. `uv tool upgrade --all` + `uv cache prune`), gems, rust, duckdb, zsh.
"$HOME/.local/bin/upgrade"

# Builder Toolbox keeps every superseded tool version until cleaned (no retention setting).
toolbox clean --max-days 1

# aim keeps every capability-package snapshot forever (no gc command)
/usr/bin/python3 "$HOME/.local/bin/prune-aim-snapshots.py"

# zsh leaves a completion dump (~/.zcompdump-<ver>[.zwc]) and a cache dir
# (~/.zsh/cache/<ver>) per version; nothing removes old ones after a brew
# zsh upgrade. Keep only the current version's (runs after upgrade above,
# so "current" is already the post-upgrade zsh).
zv="$(zsh -c 'printf %s "$ZSH_VERSION"' 2>/dev/null)"
if [ -n "$zv" ]; then
  for f in "$HOME"/.zcompdump*; do
    [ -e "$f" ] || continue
    case "${f##*/}" in
      ".zcompdump-$zv" | ".zcompdump-$zv.zwc") ;;
      *) echo "removing stale $f"; rm -f "$f" ;;
    esac
  done
  for d in "$HOME"/.zsh/cache/*/; do
    [ -d "$d" ] || continue
    dn="$(basename "$d")"
    case "$dn" in
      "$zv") ;;
      # only remove version-shaped dirs; leave e.g. cache/completions alone
      [0-9]*) echo "removing stale $d"; rm -rf "$d" ;;
    esac
  done
fi

# APFS transparent compression of source trees (skips already-compressed files;
# -s 5 = only keep compression when it saves >=5%). Last, to catch upgrade output.
afsctool -c -J4 -T LZFSE -s 5 "$HOME/src"

df -h /System/Volumes/Data | tail -1
echo "=== done $(date) ==="
