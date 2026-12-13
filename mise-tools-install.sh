#!/usr/bin/env bash

# shellcheck source=./helpers.sh
source ./helpers.sh
scriptheader "${BASH_SOURCE:-$_}"

MISEX=(mise x --)
MISEUSE=(mise use -g -y)

heading "installing local tools with mise"

# This script installs what is missing and leaves installed runtimes and
# packages at their version. `./upgrade.sh` moves them to the latest.

# Runs `mise use -g` for each tool mise does not have installed and active.
mise_use_missing() {
	local tool
	for tool in "$@"; do
		mise where "${tool%%@*}" >/dev/null 2>&1 || "${MISEUSE[@]}" "${tool}"
	done
}

# first ensure config.toml and the package lists its postinstall hooks read
# (python, ruby) are in place
symlink_file "config/mise/config.toml" "${HOME}/.config/mise/config.toml"
symlink_file "config/mise/default-python-packages" "${HOME}/.config/mise/default-python-packages"
symlink_file "config/mise/default-gems" "${HOME}/.config/mise/default-gems"

# mise stops reading ~/.default-{python,npm,go}-packages and ~/.default-gems in
# 2027.11 and warns about them until then. Remove the links earlier versions of
# this repo made; their packages are now postinstall hooks or npm:/go: tools.
for old in .default-python-packages .default-npm-packages .default-go-packages .default-gems; do
	if [ -L "${HOME}/${old}" ] && [[ "$(readlink "${HOME}/${old}")" == "${PWD}/"* ]]; then
		rm -f "${HOME}/${old}"
	fi
done
mise -q -y trust 1>/dev/null 2>&1
mise -y install
command -v mise >/dev/null && eval "$(mise activate bash)"
command -v mise >/dev/null && eval "$(mise hook-env)"

subheading "installing latest python for user"
mise_use_missing python

# pip compares names case-insensitively, with - _ and . equivalent
pip_installed="$("${MISEX[@]}" python3 -m pip list --format=freeze 2>/dev/null |
	awk '{n=$1; sub(/==.*/, "", n); n=tolower(n); gsub(/[-_.]+/, "-", n); print n}')"
missing=()
while read -r pkg; do
	name="$(printf '%s' "${pkg%%[<>=!~\[]*}" | tr '[:upper:]_.' '[:lower:]--')"
	grep -qx -- "${name}" <<<"${pip_installed}" || missing+=("${pkg}")
done < <(list_entries "dependencies/default-python-packages")
if [ "${#missing[@]}" -gt 0 ]; then
	# one unresolvable package fails the whole pip invocation, so fall back to
	# per-package installs (skips just the bad one)
	"${MISEX[@]}" python3 -m pip install "${missing[@]}" || {
		echo "WARNING: bulk pip install failed; retrying per package"
		for pkg in "${missing[@]}"; do
			"${MISEX[@]}" python3 -m pip install "${pkg}"
		done
	}
fi

# npm and go CLIs (aws-cdk, prettier, lazygit, ...) are npm:/go: tools in
# config/mise/config.toml, installed by `mise -y install` above.
mise_use_missing node@lts go@latest

subheading "ensure neovim ruby gem installed"

# Note - requires zlib and sqlite Brew cellars on Macos
# workaround compile bug with ruby if those cellars are not yet present
[ -d /usr/local/opt/sqlite ] || sudo mkdir -p /usr/local/opt/sqlite
[ -d /usr/local/opt/zlib/lib ] || sudo mkdir -p /usr/local/opt/zlib/lib

# install latest stable version and use globally
mise_use_missing ruby@latest
gems_installed="$("${MISEX[@]}" gem list --no-versions 2>/dev/null)"
missing=()
while read -r gem; do
	grep -qx -- "${gem}" <<<"${gems_installed}" || missing+=("${gem}")
done < <(list_entries "dependencies/default-gems")
if [ "${#missing[@]}" -gt 0 ]; then
	"${MISEX[@]}" gem install "${missing[@]}"
fi

mise_use_missing terraform@latest tree-sitter@latest pre-commit@latest

scriptfooter "${BASH_SOURCE:-$_}"
