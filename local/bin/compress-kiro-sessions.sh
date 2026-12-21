#!/bin/bash
# One-shot: compress each ~/.kiro/sessions/<id> dir into <id>.tar.zst and remove the dir.
# Skips _global and any session touched in the last 2 days (Kiro may still be writing).
set -u
FIND=/usr/bin/find
TAR=/usr/bin/tar
ZSTD=/opt/homebrew/bin/zstd
CUTOFF=$(date -v-2d '+%Y-%m-%dT%H:%M:%S')
cd "$HOME/.kiro/sessions" || exit 1
done=0 skipped=0 failed=0
for d in */; do
  d=${d%/}
  [ "$d" = "_global" ] && continue
  [ -d "$d" ] || continue
  # Ignore .index: Kiro's reindexer rewrites it in every session dir.
  if "$FIND" "$d" -name .index -prune -o -newermt "$CUTOFF" -print -quit | grep -q .; then
    skipped=$((skipped+1)); continue
  fi
  if "$TAR" -cf - "$d" | "$ZSTD" -q -f -o "$d.tar.zst"; then
    rm -rf "$d"; done=$((done+1))
  else
    rm -f "$d.tar.zst"; failed=$((failed+1))
  fi
done
echo "compressed=$done skipped_recent=$skipped failed=$failed"
