#!/usr/bin/env bash

# This script can either be run locally, or via curl as such:
#  sh -c "$(curl -fsSL https://raw.githubusercontent.com/jsamuel1/dot-files/main/bootstrap.sh)"
#
# Or if running via ssm/remote run commands, add in nohup
#  nohup sh -c "$(curl -fsSL https://raw.githubusercontent.com/jsamuel1/dot-files/main/bootstrap.sh)"

# Ensure USER and HOME are set -- when running first-time w/ SSM or in a container, these may not be.
export USER=${USER:-$(id -u -n)}
export HOME="${HOME:-$(eval echo "~${USER}")}"

GITREPO=${GITREPO:-dot-files}
GITORG=${GITORG:-jsamuel1}
GITREMOTE=${GITREMOTE:-https://github.com/${GITORG}/${GITREPO}.git}
BRANCH=${BRANCH:-main}
UPDATE=${UPDATE:-1}

# if current directory is a git repo, use it.
# if not, is there a git repo in $HOME/src/$GITREPO?
# if not, we'll clone to a new directory
# then run from that directory
if [ ! -d .git ]; then
	if [ ! -d "${HOME}/src/${GITREPO}/.git" ]; then
		echo "cloning ${GITREMOTE}"
		git clone "${GITREMOTE}" "${HOME}/src/${GITREPO}" --branch "${BRANCH}" --depth 1
	fi
	echo "cd ${HOME}/src/${GITREPO}"
	cd "${HOME}/src/${GITREPO}" || exit 1
	exec bash -c "UPDATE=0 ./bootstrap.sh" "${@}"
fi

echo "running from $(pwd)"
echo "home: ${HOME}"
echo "user: ${USER}"

if [ "${UPDATE}" -ne 0 ]; then
	echo "updating"
	git pull origin "${BRANCH}"
	exec bash -c "UPDATE=0 ./bootstrap.sh" "${@}"
fi

# shellcheck source=./helpers.sh
source ./helpers.sh
scriptheader "${BASH_SOURCE:-$_}"

# Keep-alive: update existing `sudo` time stamp until script has finished
sudo_alive

# Ask for the administrator password upfront
APT=0
DNF=0
SKIPAWSCLI=0

if is_wsl; then
	subsubheading "Windows Subsystem for Linux (WSL) detected"
fi

# Cloud desktops and fresh images default to UTC. Override with TIMEZONE=... to skip/change.
set_timezone "${TIMEZONE:-Australia/Melbourne}"

# /tmp age-out rules and tmpfs inode limit (no-op on macOS / without systemd)
source ./tmp-setup.sh

if is_mac; then
	subsubheading "MacOS detected"
	./macos.sh
elif is_amazonlinux2023; then
	subsubheading "Amazon Linux 2023 detected"
	DNF=1
	APT=0
	SKIPAWSCLI=1
elif [ -v SOMMELIER_VERSION ]; then
	subsubheading "Linux on chromebook detected"
	# run to fix some ubuntu issues
	./fix-cros-ui-config-pkg.sh
	APT=1
	DNF=0
elif command -v dnf >/dev/null; then
	APT=0
	DNF=1
elif command -v apt >/dev/null; then
	APT=1
	DNF=0
fi

# Workplace repos checked out next to this one (../dot-files-<workplace>) can
# hold env that the installs below need, such as a module proxy setting for
# a network that blocks the default one. Link their local/lib/*.env.sh into
# ~/.local/lib now and load them, before any package or mise install. Each
# workplace repo's own link script still links the rest of its files later.
subheading "loading workplace env before installs"
for workplace_env in "${PWD%/*}"/dot-files-*/local/lib/*.env.sh; do
	[ -r "${workplace_env}" ] || continue
	symlink_file "${workplace_env}" "${HOME}/.local/lib/${workplace_env##*/}"
done
unset workplace_env
# shellcheck source=./dots/shellenv
. ./dots/shellenv

# Install base apt packages
[[ $APT -ne 0 ]] && source ./apt-install.sh
[[ $DNF -ne 0 ]] && source ./dnf-install.sh

source ./mise-tools-install.sh

# rust must be after ruby and node
source ./rust-install.sh

source ./tools_install_from_source.sh

# herdr (AI-agent terminal workspace manager) + workflow plugins
source ./herdr-install.sh

# DuckDB CLI via the official installer, when it is not installed yet.
# `./upgrade.sh duckdb` updates it to the latest stable release.
if [ ! -x "${HOME}/.duckdb/cli/latest/duckdb" ]; then
	source ./duckdb-install.sh
fi

if [[ -x /usr/bin/nvim ]]; then
	subheading "ensure nvim is our default vim editor"
	sudo update-alternatives --set vim /usr/bin/nvim
fi

# Fonts are installed once; their version is not critical, and the clone is
# several GB. `./upgrade.sh fonts` updates them.
if ! is_mac && ! is_wsl && [ ! -d "${HOME}/.local/share/fonts/NerdFonts" ]; then
	heading "installing nerd-fonts"
	clone_or_pull https://github.com/ryanoasis/nerd-fonts.git ~/src/nerd-fonts/ shallow
	# the installer takes a subcommand; with none it prints usage and installs nothing
	~/src/nerd-fonts/install.sh install all
fi

if ! is_mac && [[ $SKIPAWSCLI -eq 0 ]]; then
	if [ "$UPDATE" -eq 1 ] || ! command -v aws >/dev/null || [[ "$(aws --version)" != *"aws-cli/2"* ]]; then
		heading "Installing/Updating AWS Cli 2"
		curl "https://awscli.amazonaws.com/awscli-exe-linux-$(arch).zip" -o "awscliv2.zip"
		unzip -q awscliv2.zip
		sudo ./aws/install --update
		rm -rf ./aws
		rm awscliv2.zip
	fi
fi

# MacOS will handle VSCode extension withs Brew
# All other OS will install with code --install-extension
if ! is_mac && ! is_wsl; then
	## get list of extensions with code --list-extensions
	if command -v code >/dev/null; then
		code --list-extensions | grep -v -f - "dependencies/vscodeextensions.txt" | awk '!/^[[:space:]]*(#|$)/' - | xargs -r -L1 code --force --install-extension
	fi
	if command -v code-insiders >/dev/null; then
		code-insiders --list-extensions | grep -v -f - "dependencies/vscodeextensions.txt" | awk '!/^[[:space:]]*(#|$)/' - | xargs -r -L1 code-insiders --force --install-extension
	fi
fi

scriptheader "settings.py"
./settings.py --no-dryrun
scriptfooter "settings.py"

subheading "Searching for broken symlinks"
cleanup_broken_symlinks "${HOME}" true
cleanup_broken_symlinks "${HOME}/.config"
cleanup_broken_symlinks "${HOME}/.local"
cleanup_broken_symlinks "${HOME}/.zsh"
cleanup_broken_symlinks "${HOME}/.ssh"
cleanup_broken_symlinks "${HOME}/.docker"

subheading "git config stub"
# ~/.gitconfig is a real, machine-local file (user.email etc.) that includes
# the shared config via ~/.gitconfig-shared. This keeps `git config --global`
# writes on the machine instead of polluting the repo.
# Migrate from the old setup where ~/.gitconfig was a symlink into this repo.
if [ -L "${HOME}/.gitconfig" ]; then
	rm "${HOME}/.gitconfig"
fi
if [ ! -f "${HOME}/.gitconfig" ]; then
	cat >"${HOME}/.gitconfig" <<-'EOF'
		# Machine-local git config — safe target for `git config --global`.
		# Shared settings come from the include below (symlinked from dot-files).
		# [user] must stay ABOVE the include: the shared config ends with an
		# includeIf for ~/.gitconfig-src (per-machine overrides for repos under
		# ~/src/), and later values win — the include must come last.
		[user]
			# git config --global user.email you@example.com
		[include]
			path = ~/.gitconfig-shared
	EOF
	echo "Created ~/.gitconfig stub."
fi
if [ -z "$(git config --global user.email || true)" ]; then
	subsubheading "NOTE: no git email set for this machine." "Run: git config --global user.email <you@example.com>"
fi

subheading "Installing Shell integrations"

mise trust "${HOME}/.config/mise/config.toml"

# Clone fzf and zsh-completions when either is missing (or an old
# powerlevel10k clone is still there to remove). `./upgrade.sh zsh` pulls them.
if [ ! -x "${HOME}/.fzf/bin/fzf" ] || [ ! -d "${HOME}/.local/lib/zsh-completions/.git" ] ||
	[ -d "${HOME}/.zsh/plugins/powerlevel10k" ]; then
	subheading "Installing zsh plugins and theme"
	"${HOME}/.local/bin/update-zsh-plugins.sh"
fi

# Set zsh as default shell
if ! is_mac && [[ "$(awk -F: -v u="${USER}" 'u==$1&&$0=$NF' /etc/passwd)" != "$(which zsh)" ]]; then
  sudo chsh -s "$(which zsh)" "$(whoami)" || true
elif is_mac && [[ "$(dscl . -read /Users/"$USER" UserShell | cut -d' ' -f2)" != "$(which zsh)" ]]; then
  sudo dscl . -create "/Users/${USER}" UserShell "$(which zsh)"
fi

scriptfooter "${BASH_SOURCE:-$_}"
