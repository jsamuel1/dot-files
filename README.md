# dot-files

Run bootstrap.sh to setup the common tools and packages and then
symlink dot-files to your home directory.
This script has worked at various points in time on my machine, running one of:

- Mac OS
- Linux (Amazon Linux 2023, Debian, Ubuntu — including WSL)

The scripts will install operating system packages, along with:

- [neovim](https://github.com/neovim/neovim)
- zsh with [starship](https://starship.rs/) prompt and vendored plugins
- [mise](https://github.com/jdx/mise) and default languages/tools via mise
  (node, python, ruby, go, terraform, bun, fastfetch, ...)
- [DuckDB CLI](https://duckdb.org/) via its official installer, into
  `~/.duckdb/cli/latest` (`./upgrade.sh duckdb` updates it to the latest
  stable release). The installer script is pinned by SHA-256 in
  `duckdb-install.sh`; if upstream changes it, bootstrap skips DuckDB until
  you review the new script and update the pin.

## Shell startup

See [docs/shell-startup.md](docs/shell-startup.md) for which files each shell
loads (zsh, bash, and POSIX `sh` including Alpine's BusyBox `ash`), and how to
add workplace or box specific settings in `~/.local/lib` without editing the
core files.

## Timezone

`bootstrap.sh` sets the system timezone to `Australia/Melbourne` (cloud
desktops and fresh images default to UTC). Override per machine:

```sh
TIMEZONE=Europe/Dublin ./bootstrap.sh
```

## Git configuration

`~/.gitconfig` is a machine-local file (created by `bootstrap.sh`) holding
per-machine settings like `user.email` — `git config --global` writes there.
Shared settings live in `~/.gitconfig-shared`, symlinked from
`dots/gitconfig-shared` in this repo.

On a new machine, set your email once:

```sh
git config --global user.email you@example.com
```

If a `~/.gitconfig-src` file exists, it is applied as overrides for repos
under `~/src/` only (and silently skipped when absent).

## Installation

Run from internet:

git and curl must be installed.

```sh
    sh -c "$(curl -fsSL https://raw.githubusercontent.com/jsamuel1/dot-files/main/bootstrap.sh)"
```

Run from local:

```sh
    UPDATE=0 ./bootstrap.sh
```

To update and run from local:

```sh
    ./bootstrap.sh
```

## Upgrading

`bootstrap.sh` installs what is missing and skips most things that are
already installed. `upgrade.sh` moves installed things to their latest
version:

```sh
    ./upgrade.sh              # every component
    ./upgrade.sh neovim go    # only the named components
    ./upgrade.sh --list       # list the components
    ./upgrade.sh -n           # print what would run, and run nothing
```

## Mac

- AppStore must be logged in before running `bootstrap.sh`
- xcode must be installable
- Installs [Homebrew](https://brew.sh/), along with AppStore packages via brew  
  _BrewFile_ defines the packages to install.
- Installs default settings for macos, defined in _macdefaults.sh_
- Changes the default login shell to zsh
- Chrome extensions: registers Copy Page URL from the Web Store (Chrome asks
  once to enable it), and downloads the unpublished TabSage release to
  `~/.local/share/chrome-extensions/tabsage`. Load TabSage once via
  chrome://extensions → Developer mode → Load unpacked; re-runs update it.

### Setup iTerm default profile

iTerm2 preferences are loaded automatically from the `iTerm2/` folder in this
repo (configured by `macos.sh` via `PrefsCustomFolder`).
