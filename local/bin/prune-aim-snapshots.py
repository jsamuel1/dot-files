#!/usr/bin/env python3
"""Prune ~/.aim/packages eventId snapshots: keep the two newest per package,
plus whatever the package's `current` symlink points at. aim has no gc of its own."""
import os
import shutil

base = os.path.expanduser("~/.aim/packages")
if not os.path.isdir(base):
    raise SystemExit(0)
deleted = 0
for pkg in sorted(os.listdir(base)):
    p = os.path.join(base, pkg)
    if not os.path.isdir(p):
        continue
    events = [e for e in os.listdir(p)
              if e.startswith("eventId-") and os.path.isdir(os.path.join(p, e))]
    keep = set()
    cur = os.path.join(p, "current")
    if os.path.islink(cur):
        keep.add(os.path.basename(os.readlink(cur)))
    events.sort(key=lambda e: os.stat(os.path.join(p, e)).st_mtime, reverse=True)
    keep.update(events[:2])
    for e in events:
        if e not in keep:
            shutil.rmtree(os.path.join(p, e), ignore_errors=True)
            deleted += 1
print(f"aim snapshots pruned: {deleted}")
