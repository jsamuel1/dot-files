#!/bin/sh
# tph-recovery-fix.sh — Run from macOS Recovery Terminal to delete the corrupt
# Octagon trust DB (TrustedPeersHelper.db) that blocks iCloud Keychain.
# Recovery has no `log`, `otctl` or `sudo`; this uses only sh/find/cp/rm.
#
# It removes BOTH copies, because TrustedPeersHelper re-migrates the legacy
# one into the data vault on next boot if it is still there:
#   1. the data-vault copy:
#      /private/var/containers/Data/ProtectedSystem/<UUID>/Data/<DB>
#   2. the legacy per-user copy it migrates from:
#      /Users/<user>/Library/Keychains/<UUID>/<DB>
# Only files named exactly com.apple.security.keychain-defaultContext.
# TrustedPeersHelper.db (+ -wal/-shm/.migration-*) are touched. keychain-2.db,
# user.kb and the "keychain-.TrustedPeersHelper.db" sibling are left alone.
#
# Companion to macos-fix-icloud-keychain-trust.sh, which copies this file to
# ~/tph-fix.sh and prints the exact command to type in Recovery.
#
# Usage (Recovery Terminal):
#   sh "/Volumes/Macintosh HD - Data/Users/<you>/tph-fix.sh"
#
# Dry run:  add --dry-run

set -eu

DB=com.apple.security.keychain-defaultContext.TrustedPeersHelper.db
DRY=0
[ "${1:-}" = "--dry-run" ] && DRY=1

# Refuse to run on a booted system: the vault copy is unreachable there and
# the right tool is the main script.
if [ -d /System/Volumes/Data/private/var/containers ] && [ ! -d /Volumes/Macintosh\ HD\ -\ Data ] && [ -z "${FORCE_BOOTED:-}" ]; then
  if ! [ -f /etc/rc.cdrom ] && [ "$(sysctl -n kern.bootargs 2>/dev/null | grep -c rd=)" = 0 ]; then
    echo "This looks like a normal boot, not Recovery. Run macos-fix-icloud-keychain-trust.sh instead." >&2
    echo "(Set FORCE_BOOTED=1 to override.)" >&2
    exit 1
  fi
fi

# The script sits in the user's home on the data volume; derive both from it.
home=$(cd "$(dirname "$0")" && pwd)
vol=${home%%/Users/*}
if [ "$vol" = "$home" ] || [ ! -d "$vol/private/var" ]; then
  echo "Cannot work out the data volume from $home." >&2
  echo "Expected this script at /Volumes/<Data volume>/Users/<you>/tph-fix.sh" >&2
  echo "  ls /Volumes" >&2
  echo "  diskutil apfs unlockVolume \"Macintosh HD - Data\"" >&2
  exit 1
fi

echo "Volume:  $vol"
echo "Home:    $home"
echo

echo "Searching for $DB ..."
# -maxdepth keeps this fast; both locations are exactly one UUID dir deep.
# Paths contain spaces ("Macintosh HD - Data"), so everything below iterates
# line-by-line, never via unquoted word splitting.
vault=$(find "$vol/private/var/containers/Data/ProtectedSystem" -maxdepth 3 -name "$DB" 2>/dev/null || true)
legacy=$(find "$home/Library/Keychains" -maxdepth 2 -name "$DB" 2>/dev/null || true)

if [ -z "$vault$legacy" ]; then
  echo "Nothing found. Either already clean, or the data volume is not mounted/unlocked." >&2
  exit 1
fi

# Collect every sibling (db, -wal, -shm, .migration-*) of each hit, one per line.
targets=$(printf '%s\n%s\n' "$vault" "$legacy" | sed '/^$/d' | while IFS= read -r f; do
  dir=$(dirname "$f")
  find "$dir" -maxdepth 1 -name "$DB*" 2>/dev/null
done | sort -u)

echo "Will back up and delete:"
printf '%s\n' "$targets" | while IFS= read -r t; do
  [ -n "$t" ] && ls -la "$t"
done
echo
[ -n "$vault" ]  && echo "  vault copy:  yes" || echo "  vault copy:  none (ok if already removed)"
[ -n "$legacy" ] && echo "  legacy copy: yes (this is what re-creates the vault copy at boot)" || echo "  legacy copy: none"
echo

stamp=$(date +%Y%m%d-%H%M%S)
backup="$home/tph-backup/$stamp"

if [ "$DRY" = 1 ]; then
  echo "[dry-run] would copy the files above to $backup/{vault,legacy}-<UUID>/ and delete them."
  exit 0
fi

printf 'Back up and delete these files? [y/N] '
read -r ans
case "$ans" in y|Y|yes|YES) ;; *) echo "Aborted."; exit 1 ;; esac

mkdir -p "$backup"
printf '%s\n' "$targets" | while IFS= read -r t; do
  [ -n "$t" ] || continue
  # Keep each source dir apart in the backup: several Keychains/<UUID>/ dirs
  # can hold the same filename.
  uuid=$(basename "$(dirname "$t")")
  [ "$uuid" = Data ] && uuid=$(basename "$(dirname "$(dirname "$t")")")
  case "$t" in
    */ProtectedSystem/*) dest="$backup/vault-$uuid" ;;
    *)                   dest="$backup/legacy-$uuid" ;;
  esac
  mkdir -p "$dest"
  cp "$t" "$dest/"
  rm "$t"
  echo "removed $t"
done

# Recovery runs as root; hand the backup back to the user.
owner=$(stat -f '%u:%g' "$home" 2>/dev/null || true)
[ -n "$owner" ] && chown -R "$owner" "$home/tph-backup" 2>/dev/null || true

echo
echo "Done. Backup in $backup"
echo
echo "Now: Apple menu > Restart. Then sign in to iCloud, turn on"
echo "Passwords & Keychain, approve with your iPhone passcode, and run:"
echo "  macos-fix-icloud-keychain-trust.sh --check"
echo "Expect 'corruption log lines: 0' and 'State: Ready'."
