#!/usr/bin/env bash

# shellcheck source=./helpers.sh
source ./helpers.sh
scriptheader "${BASH_SOURCE:-$_}"

subheading "installing base dnf packages"

# Every step below runs only when its result is missing. This script installs;
# `./upgrade.sh system` is what upgrades.

mapfile -t missing < <(dnf_missing dnf-plugins-core 'dnf-command(config-manager)')
if [ "${#missing[@]}" -gt 0 ]; then
	sudo dnf -y install "${missing[@]}"
fi
if [ ! -f /etc/yum.repos.d/mise.repo ]; then
	sudo dnf config-manager --add-repo https://mise.jdx.dev/rpm/mise.repo
fi
if [ ! -f /etc/yum.repos.d/gh-cli.repo ]; then
	sudo dnf config-manager --add-repo https://cli.github.com/packages/rpm/gh-cli.repo
fi

if is_amazonlinux2023; then
	if [ -n "$(dnf_missing docker)" ]; then
		sudo dnf -y install docker
	fi
	systemctl is-enabled --quiet docker || sudo systemctl enable docker
	systemctl is-active --quiet docker || sudo systemctl start docker
	if ! id -nG "$(whoami)" | tr ' ' '\n' | grep -qx docker; then
		sudo usermod -aG docker "$(whoami)"
	fi
	if ! compgen -G '/etc/yum.repos.d/_copr*faramirza*al2023.repo' >/dev/null; then
		sudo dnf copr enable -y faramirza/al2023
	fi
fi

if ! is_wsl; then
	if [ ! -f /etc/yum.repos.d/vscode.repo ]; then
		subheading "adding vscode repo"
		sudo rpm --import https://packages.microsoft.com/keys/microsoft.asc
		sudo sh -c 'echo -e "[code]\nname=Visual Studio Code\nbaseurl=https://packages.microsoft.com/yumrepos/vscode\nenabled=1\ngpgcheck=1\ngpgkey=https://packages.microsoft.com/keys/microsoft.asc" > /etc/yum.repos.d/vscode.repo'
		sudo dnf check-update
	fi
	if [ -n "$(dnf_missing code)" ]; then
		subheading "installing vscode"
		sudo dnf -y install code
	fi
fi

# 1Password CLI (`op`), from 1Password's own signed repo; macOS gets it from
# the Brewfile.
if [ ! -f /etc/yum.repos.d/1password.repo ]; then
	subheading "adding 1password repo"
	sudo rpm --import https://downloads.1password.com/linux/keys/1password.asc
	sudo sh -c 'echo -e "[1password]\nname=1Password Stable Channel\nbaseurl=https://downloads.1password.com/linux/rpm/stable/\$basearch\nenabled=1\ngpgcheck=1\nrepo_gpgcheck=1\ngpgkey=https://downloads.1password.com/linux/keys/1password.asc" > /etc/yum.repos.d/1password.repo'
fi
if [ -n "$(dnf_missing 1password-cli)" ]; then
	subheading "installing 1password-cli"
	sudo dnf -y install 1password-cli
fi

# AWS Session Manager plugin, used by `aws ssm start-session` (and `axe`).
# AWS publishes it as a standalone RPM rather than a repo.
if [ -n "$(dnf_missing session-manager-plugin)" ]; then
	subheading "installing session-manager-plugin"
	case "$(uname -m)" in
	aarch64) ssm_arch=linux_arm64 ;;
	*) ssm_arch=linux_64bit ;;
	esac
	sudo dnf -y install "https://s3.amazonaws.com/session-manager-downloads/plugin/latest/${ssm_arch}/session-manager-plugin.rpm"
	unset ssm_arch
fi

# Full curl, not curl-minimal (the default on Amazon Linux 2023). The two
# conflict, so a plain install is skipped; --allowerasing swaps them.
# curl-minimal also provides the name `curl`, so test for the package itself.
if rpm -q curl-minimal >/dev/null 2>&1 || ! rpm -q curl >/dev/null 2>&1; then
	sudo dnf -y install --allowerasing curl
fi

# --skip-broken (strict=0) so one unavailable package warns instead of
# aborting the whole transaction
# shellcheck disable=SC2046
mapfile -t missing < <(dnf_missing $(awk '! /^ *(#|$)/ {print $1}' dependencies/dnfrequirements.txt))
if [ "${#missing[@]}" -gt 0 ]; then
	sudo dnf -y --skip-broken install "${missing[@]}"
fi

scriptfooter "${BASH_SOURCE:-$_}"
