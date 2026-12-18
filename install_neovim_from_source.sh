#!/usr/bin/env bash
# derived from
#from https://gist.github.com/kawaz/393c7f62fe6e857cc3d9
#and https://gist.github.com/darcyparker/153124662b05c679c417

# shellcheck source=./helpers.sh
source ./helpers.sh
scriptheader "${BASH_SOURCE:-$_}"

if is_amazonlinux2023; then
	# -C reads dnf's local cache, so the check costs under a second; without
	# it dnf refreshes every repo first. No cache counts as not installed.
	if ! dnf -C group list --installed 2>/dev/null | grep -qi 'Development Tools'; then
		sudo dnf groups install -y Development\ tools
	fi
	mapfile -t missing < <(dnf_missing openssl-devel wget cmake python python-devel python-pip)
	if [ "${#missing[@]}" -gt 0 ]; then
		sudo dnf install -y "${missing[@]}"
	fi
elif is_like_debian; then
	sudo apt-get -y install ninja-build gettext cmake unzip curl lua5.4 luarocks aspell
else
	heading "ERROR - Unknown OS" "Bailing" "neovim installation aborted"
	exit 1
fi

# Editor host packages: install when missing; their version is not critical.
if ! pip3 show -q pynvim >/dev/null 2>&1 || ! pip3 show -q setuptools >/dev/null 2>&1; then
	pip3 install pynvim setuptools --upgrade
fi
gem list -i neovim >/dev/null 2>&1 || gem install neovim
npm ls -g neovim --depth=0 >/dev/null 2>&1 || npm install -g neovim

(
	# An installed nvim is left alone: no pull, no build. `./upgrade.sh neovim`
	# sets NEOVIM_UPGRADE=1 to pull and rebuild on purpose.
	if command -v nvim >/dev/null && [ "${NEOVIM_UPGRADE:-0}" != "1" ]; then
		subsubheading "neovim already installed; ./upgrade.sh neovim rebuilds it"
		exit 0
	fi

	clone_or_pull https://github.com/neovim/neovim ~/src/neovim

	# don't build if installed nvim is same git hash
	if command -v nvim >/dev/null &&
		nvim -v | grep -q "$(git -C ~/src/neovim rev-parse --short HEAD)"; then
		subsubheading "neovim is already built from the current source"
		exit 0
	fi

	cd ~/src/neovim || exit
	git checkout
	make distclean
	# The bundled libghostty-vt dependency is built with zig, which distro
	# repos don't ship. Use the version neovim declares, via mise.
	zig_version="$(sed -n 's/.*minimum_zig_version *= *"\([^"]*\)".*/\1/p' build.zig.zon 2>/dev/null)"
	if [ -n "${zig_version}" ] && ! command -v zig >/dev/null; then
		build=(mise x "zig@${zig_version}" -- make CMAKE_BUILD_TYPE=Release)
	else
		build=(make CMAKE_BUILD_TYPE=Release)
	fi
	# Install only a successful build, and with `cmake --install` rather than
	# `sudo make install`: the make target re-runs the build as root, which
	# leaves root-owned files in the tree (and after a failed build, a Debug
	# build).
	"${build[@]}" && sudo cmake --install build
)

scriptfooter "${BASH_SOURCE:-$_}"
