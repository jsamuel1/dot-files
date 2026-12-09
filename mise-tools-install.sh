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

# first ensure config.toml is in place
symlink_file "config/mise/config.toml" "${HOME}/.config/mise/config.toml"
mise -q -y trust 1>/dev/null 2>&1
mise -y install
command -v mise >/dev/null && eval "$(mise activate bash)"
command -v mise >/dev/null && eval "$(mise hook-env)"

subheading "installing latest python for user"
symlink_file "dependencies/default-python-packages" "$HOME/.default-python-packages"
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

mise_use_missing poetry

subheading "ensure npm modules are installed"

symlink_file "dependencies/default-npm-packages" "$HOME/.default-npm-packages"

mise_use_missing node@lts

# pnpm is the preferred node package manager. mise installs it as its own
# tool (config/mise/config.toml); node 25+ no longer ships corepack.

npm_root="$("${MISEX[@]}" npm root -g)"
missing=()
while read -r pkg; do
	# strip a trailing @version, keeping the leading @ of a scoped name
	case "${pkg}" in
	@*@*) name="${pkg%@*}" ;;
	@*) name="${pkg}" ;;
	*) name="${pkg%@*}" ;;
	esac
	[ -d "${npm_root}/${name}" ] || missing+=("${pkg}")
done < <(list_entries "dependencies/default-npm-packages")
if [ "${#missing[@]}" -gt 0 ]; then
	# one bad package (unpublished/renamed) aborts the whole npm invocation,
	# so fall back to per-package installs (skips just the bad one)
	"${MISEX[@]}" npm install -g "${missing[@]}" || {
		echo "WARNING: bulk npm install failed; retrying per package"
		for pkg in "${missing[@]}"; do
			"${MISEX[@]}" npm install -g "${pkg}"
		done
	}
fi

# symlink default go packages to ~/.default-go-package.
# Mise will use this to install them on new version of go
# see: https://mise.jdx.dev/lang/go.html#default-packages
symlink_file "dependencies/default-go-packages" "$HOME/.default-go-packages"

mise_use_missing go@latest
subheading "ensure go tools are installed"
# Install only the tools whose binary is missing, and never with -a, which
# rebuilds the whole dependency tree. A new go version gets them from mise via
# ~/.default-go-packages; `./upgrade.sh go` upgrades them.
gobin="$("${MISEX[@]}" go env GOBIN)"
[ -n "${gobin}" ] || gobin="$("${MISEX[@]}" go env GOPATH)/bin"
while read -r gopkg; do
	goname="${gopkg%@*}"
	# a trailing /vN is a major-version suffix, not the binary name
	if [[ "${goname##*/}" =~ ^v[0-9]+$ ]]; then
		goname="${goname%/*}"
	fi
	goname="${goname##*/}"
	if [ ! -x "${gobin}/${goname}" ]; then
		"${MISEX[@]}" go install "${gopkg}"
	fi
done < <(awk '! /^ *(#|$)/ {print $1}' "dependencies/default-go-packages")

subheading "ensure neovim ruby gem installed"

# Note - requires zlib and sqlite Brew cellars on Macos
# workaround compile bug with ruby if those cellars are not yet present
[ -d /usr/local/opt/sqlite ] || sudo mkdir -p /usr/local/opt/sqlite
[ -d /usr/local/opt/zlib/lib ] || sudo mkdir -p /usr/local/opt/zlib/lib

# install latest stable version and use globbaly
symlink_file "dependencies/default-gems" "$HOME/.default-gems"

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
