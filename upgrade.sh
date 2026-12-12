#!/usr/bin/env bash

# upgrade.sh - upgrade what bootstrap.sh installed, on purpose.
#
# bootstrap.sh installs what is missing and skips what is already there. This
# script is the other half: it moves installed things to their latest version.
#
#   ./upgrade.sh                upgrade every component
#   ./upgrade.sh neovim go      upgrade only the named components
#   ./upgrade.sh --list         list the components
#   ./upgrade.sh -n [names]     print what would run, and run nothing
#
# A component that fails does not stop the others; the script exits non-zero
# and names the ones that failed.

# Resolve BASH_SOURCE through any symlinks so this works when invoked via a
# symlinked name (e.g. ~/.local/bin/upgrade -> local/bin/upgrade -> ../../upgrade.sh).
_src="${BASH_SOURCE[0]}"
while [ -L "${_src}" ]; do
	_dir=$(cd -P "$(dirname "${_src}")" && pwd)
	_src=$(readlink "${_src}")
	[[ "${_src}" != /* ]] && _src="${_dir}/${_src}"
done
cd "$(dirname "${_src}")" || exit 1
unset _src _dir

# shellcheck source=./helpers.sh
source ./helpers.sh

MISEX=(mise x --)

# Component names, in the order "all" runs them.
COMPONENTS=(system mise python npm go gems rust neovim fonts duckdb zsh)

describe() {
	case "$1" in
	system) echo "OS packages (brew on macOS, else dnf or apt)" ;;
	mise) echo "mise-managed runtimes and tools (mise up), then prune old versions" ;;
	python) echo "pip, dependencies/default-python-packages, uv tools (repair, python upgrade, tool upgrade, cache prune)" ;;
	npm) echo "dependencies/default-npm-packages" ;;
	go) echo "dependencies/default-go-packages" ;;
	gems) echo "dependencies/default-gems" ;;
	rust) echo "rustup toolchains, dependencies/cargorequirements.txt" ;;
	neovim) echo "pull ~/src/neovim and rebuild when the source changed (Linux)" ;;
	fonts) echo "pull and reinstall nerd-fonts (Linux, not WSL)" ;;
	duckdb) echo "DuckDB CLI, latest stable" ;;
	zsh) echo "fzf and zsh-completions clones" ;;
	esac
}

upgrade_system() {
	if is_mac; then
		brew update && HOMEBREW_ACCEPT_EULA=Y brew upgrade && brew cleanup
	elif command -v dnf >/dev/null; then
		sudo dnf -y upgrade
	elif command -v apt-get >/dev/null; then
		sudo apt-get update && sudo apt-get -y upgrade
	else
		echo "no supported package manager found"
		return 1
	fi
}

upgrade_mise() {
	mise up -y || return 1
	mise prune -y || true
}

upgrade_python() {
	"${MISEX[@]}" python3 -m pip install --upgrade pip || return 1
	"${MISEX[@]}" python3 -m pip install --upgrade -r dependencies/default-python-packages || return 1
	if command -v uv >/dev/null; then
		# Rebuild tools whose Python was removed; `uv tool upgrade` cannot.
		./local/bin/uv-tool-repair.py || return 1
		# Pull installed Pythons up to their latest patch and migrate tool
		# environments to them. This is the canonical way to keep uv tools
		# healthy across Python releases; it's what should have been run
		# instead of `uv python uninstall <patch>`.
		uv python upgrade || true
		uv tool upgrade --all
		uv cache prune || true
	fi
}

upgrade_npm() {
	awkxargs dependencies/default-npm-packages "${MISEX[@]}" npm install -g
}

upgrade_go() {
	# the list pins each tool at @latest, so a plain install upgrades it
	awkxargs 1 dependencies/default-go-packages "${MISEX[@]}" go install
}

upgrade_gems() {
	awkxargs dependencies/default-gems "${MISEX[@]}" gem install
}

upgrade_rust() {
	rustup update || return 1
	# cargo install upgrades a crate when a newer version exists
	awkxargs dependencies/cargorequirements.txt cargo install
}

upgrade_neovim() {
	if is_like_debian || is_amazonlinux2023; then
		NEOVIM_UPGRADE=1 ./install_neovim_from_source.sh
	else
		echo "neovim is not built from source on this OS; the system component upgrades it"
	fi
}

upgrade_fonts() {
	if is_mac || is_wsl; then
		echo "fonts are not installed from the nerd-fonts clone on this OS"
		return 0
	fi
	clone_or_pull https://github.com/ryanoasis/nerd-fonts.git ~/src/nerd-fonts/ shallow
	~/src/nerd-fonts/install.sh
}

upgrade_duckdb() {
	./duckdb-install.sh
}

upgrade_zsh() {
	"${HOME}/.local/bin/update-zsh-plugins.sh"
}

is_component() {
	local name
	for name in "${COMPONENTS[@]}"; do
		[ "${name}" = "$1" ] && return 0
	done
	return 1
}

list_components() {
	local name
	for name in "${COMPONENTS[@]}"; do
		printf '  %-8s %s\n' "${name}" "$(describe "${name}")"
	done
}

DRYRUN=0
selected=()
for arg in "$@"; do
	case "${arg}" in
	-l | --list)
		echo "Components (all run when none is named):"
		list_components
		exit 0
		;;
	-n | --dry-run) DRYRUN=1 ;;
	-h | --help)
		sed -n '3,14p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
		echo
		echo "Components:"
		list_components
		exit 0
		;;
	all) selected=("${COMPONENTS[@]}") ;;
	*)
		if ! is_component "${arg}"; then
			echo "upgrade.sh: unknown component '${arg}'" >&2
			echo "Components:" >&2
			list_components >&2
			exit 2
		fi
		selected+=("${arg}")
		;;
	esac
done
[ "${#selected[@]}" -gt 0 ] || selected=("${COMPONENTS[@]}")

if [ "${DRYRUN}" -eq 1 ]; then
	for name in "${selected[@]}"; do
		printf 'would upgrade %-8s %s\n' "${name}" "$(describe "${name}")"
	done
	exit 0
fi

scriptheader "${BASH_SOURCE[0]}"

failed=()
for name in "${selected[@]}"; do
	heading "upgrading ${name}" "$(describe "${name}")"
	if ! "upgrade_${name}"; then
		failed+=("${name}")
		subsubheading "FAILED: ${name}"
	fi
done

scriptfooter "${BASH_SOURCE[0]}"

if [ "${#failed[@]}" -gt 0 ]; then
	echo "upgrade.sh: failed: ${failed[*]}" >&2
	exit 1
fi
