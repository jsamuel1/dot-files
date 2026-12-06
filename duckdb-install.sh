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

install_duckdb() {
	local installer
	installer="$(mktemp "${TMPDIR:-/tmp}/duckdb-install.XXXXXX")" || return 1
	# Download first, so an offline run fails here instead of piping an empty
	# script into sh (which would "succeed" and install nothing).
	if ! curl -fsSL https://install.duckdb.org -o "${installer}"; then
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
	subsubheading "duckdb install/update failed (offline?); skipping"
fi

scriptfooter "${BASH_SOURCE:-$_}"
