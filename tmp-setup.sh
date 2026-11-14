#!/usr/bin/env bash

# shellcheck source=./helpers.sh
source ./helpers.sh
scriptheader "${BASH_SOURCE:-$_}"

# Keep /tmp from running out of inodes (Linux + systemd only):
#  - install the tmpfiles.d age-out rules from etc/tmpfiles.d/
#  - when /tmp is a tmpfs from tmp.mount, raise its inode cap to TMP_NR_INODES
#    via a drop-in, and remount the live /tmp to match.
# Idempotent: files are only rewritten (and units reloaded) when they change.

TMP_NR_INODES="${TMP_NR_INODES:-4m}"

function _install_if_changed {
	# _install_if_changed <src> <dest> -- returns 0 if dest was (re)written
	if sudo cmp -s "${1}" "${2}"; then
		return 1
	fi
	sudo install -D -m 0644 "${1}" "${2}"
	echo "installed ${2}"
}

if is_mac || [ ! -d /run/systemd/system ]; then
	subsubheading "No systemd; skipping /tmp setup"
else
	subheading "tmpfiles.d rules for /tmp"
	for f in etc/tmpfiles.d/*.conf; do
		_install_if_changed "${f}" "/etc/${f#etc/}" || true
	done

	VENDOR_MOUNT=/usr/lib/systemd/system/tmp.mount
	if [ "$(findmnt -no FSTYPE /tmp)" = "tmpfs" ] && [ -f "${VENDOR_MOUNT}" ] &&
		systemctl is-active --quiet tmp.mount; then
		subheading "tmp.mount inode limit (nr_inodes=${TMP_NR_INODES})"
		# Start from the distro's own Options= so only nr_inodes changes.
		VENDOR_OPTS="$(sed -n 's/^Options=//p' "${VENDOR_MOUNT}" | tail -1)"
		if [[ "${VENDOR_OPTS}" == *nr_inodes=* ]]; then
			OPTS="$(sed -E "s/nr_inodes=[^,]*/nr_inodes=${TMP_NR_INODES}/" <<<"${VENDOR_OPTS}")"
		else
			OPTS="${VENDOR_OPTS},nr_inodes=${TMP_NR_INODES}"
		fi
		DROPIN="$(mktemp)"
		printf '[Mount]\n# Written by dot-files tmp-setup.sh\nOptions=%s\n' "${OPTS}" >"${DROPIN}"
		if _install_if_changed "${DROPIN}" /etc/systemd/system/tmp.mount.d/inodes.conf; then
			sudo systemctl daemon-reload
			sudo mount -o remount,nr_inodes="${TMP_NR_INODES}" /tmp
		fi
		rm -f "${DROPIN}"
	fi
fi

scriptfooter "${BASH_SOURCE:-$_}"
