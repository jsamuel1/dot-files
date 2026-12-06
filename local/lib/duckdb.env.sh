# duckdb.env.sh - DuckDB CLI on PATH (installed by duckdb-install.sh).
# ~/.duckdb/cli/latest is a symlink to the newest installed version, so
# `duckdb` follows updates without editing this file. prepend_path skips the
# folder when DuckDB isn't installed.
prepend_path "$HOME/.duckdb/cli/latest"
