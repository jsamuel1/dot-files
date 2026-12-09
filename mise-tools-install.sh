#!/usr/bin/env bash

# shellcheck source=./helpers.sh
source ./helpers.sh
scriptheader "${BASH_SOURCE:-$_}"

MISEX=(mise x --)
MISEUSE=(mise use -g -y)

heading "installing local tools with mise"

# first ensure config.toml is in place
symlink_file "config/mise/config.toml" "${HOME}/.config/mise/config.toml"
mise -q -y trust 1>/dev/null 2>&1
mise -y install
command -v mise >/dev/null && eval "$(mise activate bash)"
command -v mise >/dev/null && eval "$(mise hook-env)"

subheading "installing latest python for user"
symlink_file "dependencies/default-python-packages" "$HOME/.default-python-packages"
"${MISEUSE[@]}" python

"${MISEX[@]}" python3 -m pip install --upgrade pip | grep -v 'already satisfied'
# pip -r is all-or-nothing: one unresolvable package fails the whole set,
# so fall back to per-package installs (skips just the bad one)
"${MISEX[@]}" python3 -m pip install --upgrade -r "dependencies/default-python-packages" | grep -v 'already satisfied'
if [ "${PIPESTATUS[0]}" -ne 0 ]; then
	echo "WARNING: bulk pip install failed; retrying per package"
	awkxargs 1 "dependencies/default-python-packages" "${MISEX[@]}" python3 -m pip install --upgrade
fi

"${MISEUSE[@]}" poetry

subheading "ensure latest npm and modules"

symlink_file "dependencies/default-npm-packages" "$HOME/.default-npm-packages"

"${MISEUSE[@]}" node@lts

# Prefer pnpm as the node package manager. corepack ships with node and
# provisions the pnpm shim without a separate global install.
"${MISEX[@]}" corepack enable pnpm

# one bad package (unpublished/renamed) aborts the whole npm invocation,
# so fall back to per-package installs (skips just the bad one)
awkxargs "dependencies/default-npm-packages" "${MISEX[@]}" npm install -g || {
	echo "WARNING: bulk npm install failed; retrying per package"
	awkxargs 1 "dependencies/default-npm-packages" "${MISEX[@]}" npm install -g
}

# symlink default go packages to ~/.default-go-package.
# Mise will use this to install them on new version of go
# see: https://mise.jdx.dev/lang/go.html#default-packages
symlink_file "dependencies/default-go-packages" "$HOME/.default-go-packages"

"${MISEUSE[@]}" go@latest
subheading "ensure go tools are installed"
# Install only the tools whose binary is missing, and never with -a, which
# rebuilds the whole dependency tree. A new go version gets them from mise via
# ~/.default-go-packages; to upgrade one, run `go install <pkg>@latest`.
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

"${MISEUSE[@]}" ruby@latest
awkxargs "dependencies/default-gems" "${MISEX[@]}" gem install

"${MISEUSE[@]}" terraform@latest
"${MISEUSE[@]}" tree-sitter@latest
"${MISEUSE[@]}" pre-commit@latest

scriptfooter "${BASH_SOURCE:-$_}"
