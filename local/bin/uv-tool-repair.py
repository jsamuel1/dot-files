#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.11"
# ///
"""uv-tool-repair.py - reinstall uv tools whose environment is broken.

A uv tool's environment points at the Python interpreter it was built with.
When that interpreter is removed (a uv-managed Python is uninstalled or
pruned, a Homebrew/mise Python is upgraded away), the tool stops working and
`uv tool upgrade` / `uv tool install --reinstall` refuse to touch it
("Invalid environment ... missing Python executable").

This script finds those tools and rebuilds each one from its own
uv-receipt.toml, so local-directory, editable, git and URL installs come back
from the same source, with the same extras, --with packages, Python request
and index options. Working tools are left alone.

    uv-tool-repair.py          repair broken tools
    uv-tool-repair.py -n       print what would be reinstalled, change nothing
    uv-tool-repair.py --all    reinstall every tool, broken or not

Before a tool is uninstalled its receipt is copied to
~/.local/state/uv-tool-repair/<tool>.toml, so a failed reinstall can be
retried by hand. Exits non-zero when any tool could not be repaired.

Called by upgrade.sh (python component) before `uv tool upgrade --all`.
"""

from __future__ import annotations

import argparse
import os
import shlex
import shutil
import subprocess
import sys
import tempfile
import tomllib
from pathlib import Path
from urllib.parse import parse_qs, urlsplit, urlunsplit

BACKUP_DIR = Path(
    os.environ.get("XDG_STATE_HOME", Path.home() / ".local" / "state")
) / "uv-tool-repair"


def normalize(name: str) -> str:
    return name.lower().replace("_", "-").replace(".", "-")


def tool_dir() -> Path:
    out = subprocess.run(
        ["uv", "tool", "dir"], check=True, capture_output=True, text=True
    )
    return Path(out.stdout.strip())


def is_broken(env: Path) -> bool:
    """True when the environment's interpreter is missing or dangling."""
    python = env / "bin" / "python"
    if os.name == "nt":
        python = env / "Scripts" / "python.exe"
    # exists() follows symlinks, so a link to a deleted interpreter is False.
    return not python.exists()


def git_ref(url: str, req: dict) -> str:
    """Turn a receipt git source into a PEP 508 `git+URL@ref#subdirectory=` URL."""
    parts = urlsplit(url)
    query = parse_qs(parts.query)
    ref = next(
        (query[k][0] for k in ("rev", "tag", "branch") if k in query),
        req.get("rev") or req.get("tag") or req.get("branch"),
    )
    subdir = query.get("subdirectory", [None])[0] or req.get("subdirectory")
    if parts.fragment.startswith("subdirectory="):
        subdir = subdir or parts.fragment.split("=", 1)[1]
    base = urlunsplit((parts.scheme, parts.netloc, parts.path, "", ""))
    spec = f"git+{base}"
    if ref:
        spec += f"@{ref}"
    if subdir:
        spec += f"#subdirectory={subdir}"
    return spec


def requirement(req: dict) -> tuple[str, bool, Path | None]:
    """Return (spec, editable, local_source) for one receipt requirement."""
    name = req["name"]
    extras = req.get("extras") or []
    extra = f"[{','.join(extras)}]" if extras else ""
    marker = f" ; {req['marker']}" if req.get("marker") else ""

    if "editable" in req:
        path = Path(req["editable"])
        return f"{path}{extra}", True, path
    if "directory" in req:
        path = Path(req["directory"])
        return f"{name}{extra} @ {path.as_uri()}{marker}", False, path
    if "path" in req:
        path = Path(req["path"])
        return f"{name}{extra} @ {path.as_uri()}{marker}", False, path
    if "git" in req:
        return f"{name}{extra} @ {git_ref(req['git'], req)}{marker}", False, None
    if "url" in req:
        return f"{name}{extra} @ {req['url']}{marker}", False, None
    return f"{name}{extra}{req.get('specifier', '')}{marker}", False, None


def write_list(lines: list, tmp: Path, label: str) -> Path:
    """Write constraint/override requirements to a file uv can read."""
    target = tmp / f"{label}.txt"
    target.write_text(
        "".join(requirement(r)[0] + "\n" if isinstance(r, dict) else f"{r}\n" for r in lines)
    )
    return target


def install_command(name: str, receipt: dict, tmp: Path) -> tuple[list[str], list[Path]]:
    """Build the `uv tool install` argv for a receipt, plus local sources it needs."""
    tool = receipt["tool"]
    reqs = tool.get("requirements", [])
    main = next(
        (r for r in reqs if normalize(r["name"]) == normalize(name)),
        reqs[0] if reqs else {"name": name},
    )

    cmd = ["uv", "tool", "install"]
    sources: list[Path] = []

    spec, editable, source = requirement(main)
    if source:
        sources.append(source)
    if editable:
        cmd += ["--editable", spec]
    else:
        cmd.append(spec)

    for req in reqs:
        if req is main:
            continue
        spec, editable, source = requirement(req)
        if source:
            sources.append(source)
        cmd += ["--with-editable" if editable else "--with", spec]

    if tool.get("python"):
        cmd += ["--python", str(tool["python"])]
    if tool.get("constraints"):
        cmd += ["--constraints", str(write_list(tool["constraints"], tmp, f"{name}-constraints"))]
    if tool.get("overrides"):
        cmd += ["--overrides", str(write_list(tool["overrides"], tmp, f"{name}-overrides"))]

    options = tool.get("options", {})
    for url in options.get("index", []) or []:
        if isinstance(url, dict):
            url = url.get("url")
        if url:
            cmd += ["--index", url]
    if options.get("index-url"):
        cmd += ["--default-index", options["index-url"]]
    for url in options.get("extra-index-url", []) or []:
        cmd += ["--index", url]
    for link in options.get("find-links", []) or []:
        cmd += ["--find-links", link]
    for key in ("index-strategy", "prerelease", "resolution"):
        if options.get(key):
            cmd += [f"--{key}", str(options[key])]

    return cmd, sources


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Reinstall uv tools whose environment is broken."
    )
    parser.add_argument("-n", "--dry-run", action="store_true",
                        help="print what would be reinstalled, change nothing")
    parser.add_argument("-a", "--all", action="store_true",
                        help="reinstall every tool, not only broken ones")
    args = parser.parse_args()

    if not shutil.which("uv"):
        print("uv-tool-repair: uv is not installed", file=sys.stderr)
        return 1

    root = tool_dir()
    if not root.is_dir():
        print("uv-tool-repair: no uv tools installed")
        return 0

    targets = sorted(
        env for env in root.iterdir()
        if (env / "uv-receipt.toml").is_file() and (args.all or is_broken(env))
    )
    if not targets:
        print("uv-tool-repair: all uv tools are healthy")
        return 0

    failed: list[str] = []
    with tempfile.TemporaryDirectory(prefix="uv-tool-repair-") as tmpdir:
        tmp = Path(tmpdir)
        for env in targets:
            name = env.name
            receipt_path = env / "uv-receipt.toml"
            try:
                receipt = tomllib.loads(receipt_path.read_text())
                cmd, sources = install_command(name, receipt, tmp)
            except (OSError, tomllib.TOMLDecodeError, KeyError) as err:
                print(f"uv-tool-repair: {name}: cannot read receipt: {err}", file=sys.stderr)
                failed.append(name)
                continue

            state = "broken" if is_broken(env) else "healthy"
            print(f"==> {name} ({state}): {shlex.join(cmd)}", flush=True)

            missing = [s for s in sources if not s.exists()]
            if missing:
                # Uninstalling would lose the receipt with nothing to rebuild from.
                print(f"    skipped: source not found: {', '.join(map(str, missing))}",
                      file=sys.stderr)
                failed.append(name)
                continue
            if args.dry_run:
                continue

            BACKUP_DIR.mkdir(parents=True, exist_ok=True)
            backup = BACKUP_DIR / f"{name}.toml"
            shutil.copy2(receipt_path, backup)

            # A broken environment blocks even `install --reinstall`, so remove it first.
            subprocess.run(["uv", "tool", "uninstall", name], check=False)
            if subprocess.run(cmd, check=False).returncode != 0:
                print(f"    FAILED: {name}; its receipt is saved at {backup}", file=sys.stderr)
                failed.append(name)

    if failed:
        print(f"uv-tool-repair: could not repair: {' '.join(failed)}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
