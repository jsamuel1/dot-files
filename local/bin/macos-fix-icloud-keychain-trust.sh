#!/bin/bash
# macos-fix-icloud-keychain-trust.sh — Repair iCloud Keychain when this Mac is
# stuck out of the trust circle because the local Octagon database is corrupt.
#
# Symptoms:
#   otctl status            -> "State: Error"
#   ckksctl status          -> "CKKS state machine: waitfortrust"
#   log (TrustedPeersHelper) -> "database corruption ... TrustedPeersHelper.db"
#   Approving from another device / entering the iPhone passcode fails.
#
# What it does:
#   1. Confirms the corruption in the unified log (refuses to run otherwise,
#      unless --force).
#   2. Stops TrustedPeersHelper, securityd, cdpd.
#   3. Backs up the Octagon DB (+ -wal/-shm) to ~/tph-backup/<timestamp>/.
#   4. Deletes the DB so TrustedPeersHelper recreates it on next launch.
#   5. Reboots (unless --no-reboot).
#
# After reboot: System Settings > [your name] > iCloud > Passwords & Keychain,
# toggle on, approve with Mac password + iPhone passcode, then run
#   macos-fix-icloud-keychain-trust.sh --check
#
# The local login keychain is not touched. Synced items return from iCloud
# once trust is re-established.
#
# The DB sits in a kernel data vault under /private/var/containers/Data/
# ProtectedSystem. With SIP on, not even root can read or delete it (the
# sandbox logs "deny file-read-data" for Full Disk Access tools too). If the
# access check fails, this script prints the Recovery-mode commands instead:
#   macos-fix-icloud-keychain-trust.sh --recovery
# That also copies tph-recovery-fix.sh to ~/tph-fix.sh so in Recovery you
# only type:  sh "/Volumes/Macintosh HD - Data/Users/<you>/tph-fix.sh"

set -euo pipefail

DB_NAME="com.apple.security.keychain-defaultContext.TrustedPeersHelper.db"
BACKUP_ROOT="$HOME/tph-backup"

usage() {
  cat <<EOF
Usage: $(basename "$0") [--check | --dry-run | --force | --no-reboot | -h]

  --check      Report Octagon/CKKS trust state and exit.
  --dry-run    Show what would be done without changing anything.
  --force      Skip the log check that confirms DB corruption.
  --no-reboot  Do everything except the reboot.
  --recovery   Print the commands to run from Recovery-mode Terminal
               (needed when the data vault blocks root).
EOF
}

recovery_instructions() {
  local uuid="$1" user vol staged src
  user=$(id -un)
  vol=$(diskutil info /System/Volumes/Data 2>/dev/null | awk -F': *' '/Volume Name/{print $2}')
  vol=${vol:-Macintosh HD - Data}

  # Stage the Recovery helper next to the home dir so it is one short path
  # away in Recovery Terminal (no PATH, no dot-files symlinks there).
  src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/tph-recovery-fix.sh"
  staged="$HOME/tph-fix.sh"
  if [ -f "$src" ]; then
    cp "$src" "$staged" && chmod 755 "$staged"
    echo "Staged Recovery helper: $staged"
  else
    echo "Warning: $src not found; printing manual commands only." >&2
    staged=""
  fi

  cat <<EOF

The DB lives in a kernel data vault; root cannot delete it while SIP is on.
Do it from Recovery:

  1. Shut down. Hold the power button until "Loading startup options".
     Options > Continue. Pick your admin user and enter its password
     (this unlocks FileVault). If it asks for a Recovery Lock password
     you don't have, stop: MDM has locked Recovery and IT must do this.
  2. Menu bar: Utilities > Terminal.
EOF
  if [ -n "$staged" ]; then
    cat <<EOF
  3. Type (tab-completion works in Recovery Terminal):

       sh "/Volumes/$vol/Users/$user/tph-fix.sh"

     It finds the DB, shows it, asks once, backs up to
     /Volumes/$vol/Users/$user/tph-backup/, deletes it.
     Add --dry-run to only look.
  4. Apple menu > Restart.
  5. Sign in to iCloud, turn on Passwords & Keychain, approve with your
     iPhone passcode. Then:  $(basename "$0") --check

Manual fallback if the helper is missing in Recovery:
EOF
  fi
  cat <<EOF
       ls "/Volumes/$vol/Users"            # if missing: diskutil apfs unlockVolume "$vol"
       D="/Volumes/$vol/private/var/containers/Data/ProtectedSystem"
       find "\$D" -name '$DB_NAME*'
       B="/Volumes/$vol/Users/$user/tph-backup"
       mkdir -p "\$B"
       cp "\$D"/${uuid:-<UUID>}/Data/$DB_NAME* "\$B/"
       rm "\$D"/${uuid:-<UUID>}/Data/$DB_NAME*
     If find shows a different UUID than ${uuid:-<UUID>}, use that one.
EOF
}

MODE=repair
FORCE=0
REBOOT=1
for arg in "$@"; do
  case "$arg" in
    --check) MODE=check ;;
    --recovery) MODE=recovery ;;
    --dry-run) MODE=dryrun ;;
    --force) FORCE=1 ;;
    --no-reboot) REBOOT=0 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; usage >&2; exit 2 ;;
  esac
done

if [ "$(uname -s)" != "Darwin" ]; then
  echo "macOS only." >&2
  exit 1
fi

status() {
  echo "== Octagon"
  otctl status 2>&1 | grep -E "^State|Flags:|Self:" | head -4 || true
  echo "== CKKS"
  ckksctl status 2>&1 | grep -E "state machine|views are active" || true
  echo "== TrustedPeersHelper DB errors (last 10 min)"
  local n
  n=$(log show --last 10m --predicate 'process == "TrustedPeersHelper"' --style compact 2>/dev/null \
      | grep -c "database corruption" || true)
  echo "   corruption log lines: $n"
}

find_db() {
  # The DB lives in a per-install UUID container under ProtectedSystem.
  # Prefer the path the log reports; fall back to a filesystem search.
  local p
  p=$(log show --last 1d --predicate 'process == "TrustedPeersHelper"' --style compact 2>/dev/null \
      | grep -oE '/private/var/containers/Data/ProtectedSystem/[^ ]*'"$DB_NAME" | head -1 || true)
  if [ -z "$p" ]; then
    p=$(sudo find /private/var/containers/Data/ProtectedSystem -maxdepth 3 -name "$DB_NAME" 2>/dev/null | head -1 || true)
  fi
  printf '%s' "$p"
}

db_uuid() {
  printf '%s' "$1" | sed -nE 's#.*/ProtectedSystem/([^/]+)/.*#\1#p'
}

if [ "$MODE" = check ]; then
  status
  exit 0
fi

if [ "$MODE" = recovery ]; then
  p=$(log show --last 1d --predicate 'process == "TrustedPeersHelper"' --style compact 2>/dev/null \
      | grep -oE '/private/var/containers/Data/ProtectedSystem/[^ ]*'"$DB_NAME" | head -1 || true)
  recovery_instructions "$(db_uuid "$p")"
  exit 0
fi

echo "This will stop the keychain trust daemons, back up and delete the Octagon"
echo "trust database, and reboot. The login keychain is not touched."
echo

status
echo

if [ "$FORCE" -eq 0 ]; then
  corrupt=$(log show --last 1d --predicate 'process == "TrustedPeersHelper"' --style compact 2>/dev/null \
      | grep -c "database corruption" || true)
  if [ "${corrupt:-0}" -eq 0 ]; then
    echo "No 'database corruption' lines from TrustedPeersHelper in the last day." >&2
    echo "This fix only applies to that failure. Re-run with --force to override." >&2
    exit 1
  fi
  echo "Confirmed: $corrupt corruption log lines in the last 24h."
fi

echo "Need sudo."
sudo -v

DB_PATH=$(find_db)
if [ -z "$DB_PATH" ]; then
  echo "Could not locate $DB_NAME under /private/var/containers/Data/ProtectedSystem." >&2
  exit 1
fi
DB_DIR=$(dirname "$DB_PATH")
echo "DB: $DB_PATH"

if ! sudo ls "$DB_DIR" >/dev/null 2>&1; then
  echo
  echo "Root cannot access $DB_DIR (data vault, SIP enabled)."
  recovery_instructions "$(db_uuid "$DB_PATH")"
  exit 1
fi

STAMP=$(date +%Y%m%d-%H%M%S)
BACKUP_DIR="$BACKUP_ROOT/$STAMP"

if [ "$MODE" = dryrun ]; then
  echo
  echo "[dry-run] would run:"
  echo "  sudo killall TrustedPeersHelper securityd cdpd"
  echo "  mkdir -p $BACKUP_DIR"
  echo "  sudo cp $DB_DIR/$DB_NAME* $BACKUP_DIR/"
  echo "  sudo rm $DB_DIR/$DB_NAME*"
  [ "$REBOOT" -eq 1 ] && echo "  sudo reboot"
  exit 0
fi

read -r -p "Proceed? [y/N] " ans
case "$ans" in y|Y|yes|YES) ;; *) echo "Aborted."; exit 1 ;; esac

echo "Stopping daemons..."
sudo killall TrustedPeersHelper securityd cdpd 2>/dev/null || true
sleep 2

echo "Backing up to $BACKUP_DIR ..."
mkdir -p "$BACKUP_DIR"
sudo cp "$DB_DIR/$DB_NAME"* "$BACKUP_DIR/"
sudo chown -R "$(id -u):$(id -g)" "$BACKUP_DIR"
ls -la "$BACKUP_DIR"

echo "Removing corrupt DB..."
sudo rm "$DB_DIR/$DB_NAME"*

cat <<EOF

Done. After reboot:
  1. System Settings > [your name] > iCloud > Passwords & Keychain > turn on.
     Approve with your Mac password and iPhone passcode.
  2. Verify:  $(basename "$0") --check
     Expect:  State: Ready   /   CKKS state machine: ready

Backup kept at $BACKUP_DIR (safe to delete once keychain syncs).
EOF

if [ "$REBOOT" -eq 1 ]; then
  echo
  read -r -p "Reboot now? [y/N] " ans
  case "$ans" in y|Y|yes|YES) sudo reboot ;; *) echo "Reboot skipped. Reboot before re-enabling iCloud Keychain." ;; esac
fi
