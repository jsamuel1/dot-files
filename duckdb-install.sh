#!/usr/bin/env bash

# shellcheck source=./helpers.sh
source ./helpers.sh
scriptheader "${BASH_SOURCE:-$_}"

# DuckDB CLI (https://duckdb.org), installed with the official installer on
# every platform so macOS and Linux share one layout:
#   ~/.duckdb/cli/<version>/duckdb, with ~/.duckdb/cli/latest -> <version>.
# local/lib/duckdb.env.sh puts ~/.duckdb/cli/latest on PATH.
#
# Re-running installs the current stable release and re-points `latest`; the
# installer skips the download when that version is already present and works.
# Set DUCKDB_VERSION to pin a release (then `latest` is left alone).
#
# The installer script is pinned by SHA-256 and checked before it runs, so a
# changed or tampered script is refused rather than executed. When upstream
# publishes a new installer, review it and update DUCKDB_INSTALLER_SHA256:
#   curl -fsSL https://install.duckdb.org | sha256sum
# Pinned: installer revision a094d57128fef49b9c92e4b7d99133c999d802bd.
DUCKDB_INSTALLER_SHA256="0d10c0ae1026adfcdb0babe7ddcdfd721f987d4286d9b3581befb8440faff318"

sha256_of() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" | cut -d' ' -f1
	elif command -v shasum >/dev/null 2>&1; then
		shasum -a 256 "$1" | cut -d' ' -f1
	else
		return 1
	fi
}

install_duckdb() {
	local installer actual
	installer="$(mktemp "${TMPDIR:-/tmp}/duckdb-install.XXXXXX")" || return 1
	# Download first, so an offline run fails here instead of piping an empty
	# script into sh (which would "succeed" and install nothing).
	if ! curl --proto '=https' --tlsv1.2 -fsSL https://install.duckdb.org -o "${installer}"; then
		rm -f "${installer}"
		return 1
	fi
	if ! actual="$(sha256_of "${installer}")"; then
		echo "duckdb: no sha256sum or shasum to verify the installer" >&2
		rm -f "${installer}"
		return 1
	fi
	if [ "${actual}" != "${DUCKDB_INSTALLER_SHA256}" ]; then
		echo "duckdb: installer checksum mismatch (got ${actual}); not running it." >&2
		echo "duckdb: review https://install.duckdb.org and update DUCKDB_INSTALLER_SHA256 in duckdb-install.sh" >&2
		rm -f "${installer}"
		return 1
	fi
	sh -e "${installer}"
	local status=$?
	rm -f "${installer}"
	return "${status}"
}

heading "installing/updating duckdb cli"
if install_duckdb; then
	subsubheading "duckdb: $("${HOME}/.duckdb/cli/latest/duckdb" --version 2>/dev/null || echo 'installed')"
else
	subsubheading "duckdb install/update failed (offline or installer checksum mismatch); skipping"
fi

scriptfooter "${BASH_SOURCE:-$_}"
