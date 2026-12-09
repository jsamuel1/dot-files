#!/usr/bin/env bash

# shellcheck source=./helpers.sh
source ./helpers.sh
scriptheader "${BASH_SOURCE:-$_}"

if ! command -v rustup >/dev/null; then  
  # see https://github.com/rust-lang/rustup#other-installation-methods for options
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- --no-modify-path -q -y
fi
# add rust to the path before proceeding
# shellcheck source=/dev/null
source ~/.cargo/env

# remove any existing rust-analyzer installed via Cargo instead of rustup
if [ -x "${HOME}/.cargo/bin/rust-analyzer" ]; then
  rm -f "${HOME}/.cargo/bin/rust-analyzer"
fi

# A fresh rustup install brings the current stable toolchain. An installed
# toolchain is left at its version; `./upgrade.sh rust` updates it.
if ! rustup show active-toolchain >/dev/null 2>&1; then
	rustup -q update
fi
# add only the components that are missing (one list call instead of four adds)
rust_components="$(rustup component list --installed)"
for component in rust-src rust-analyzer rustfmt clippy; do
	case "${rust_components}" in
	*"${component}"*) ;;
	*) rustup -q component add "${component}" ;;
	esac
done

# re-source the environment
source "$HOME/.cargo/env"

# install only the crates that are missing; `cargo install` of an installed
# crate still checks the registry for a newer version
cargo_installed="$(cargo install --list 2>/dev/null)"
missing=()
while read -r crate; do
	grep -q -- "^${crate} v" <<<"${cargo_installed}" || missing+=("${crate}")
done < <(list_entries "dependencies/cargorequirements.txt")
if [ "${#missing[@]}" -gt 0 ]; then
	cargo -q install "${missing[@]}"
fi

scriptfooter "${BASH_SOURCE:-$_}"
