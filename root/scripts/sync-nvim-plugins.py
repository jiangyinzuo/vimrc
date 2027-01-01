#!/usr/bin/env python3
"""Sync clean Git-tracked Neovim plugins from local ~/plugged/ to a remote host over SSH."""

from __future__ import annotations

import argparse
import json
import shlex
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from pathlib import Path

DEFAULT_EXCLUDES = frozenset(
    {
        "blackjack.nvim",
        "fscreen.nvim",
        "mo.nvim",
        "snake.nvim",
        "tetris.nvim",
        "wezterm.nvim",
    }
)
_DEFAULT_CACHE = Path.home() / ".cache/nvim-remote-sync/plugins-stage"
_LOCAL_PLUGGED = Path.home() / "plugged"
_LOCAL_LAZY = Path.home() / ".local/share/nvim/lazy/lazy.nvim"


@dataclass(frozen=True)
class NativeBuild:
    command: str
    stamp: str
    artifact_glob: str
    protects: tuple[str, ...]


# Pure-C plugins built locally on the remote host's architecture.
_NATIVE_BUILDS: dict[str, NativeBuild] = {
    "telescope-fzf-native.nvim": NativeBuild(
        command="make",
        stamp="build/.sync-build-commit",
        artifact_glob="build/libfzf.so",
        protects=(
            "/telescope-fzf-native.nvim/build/",
            "/telescope-fzf-native.nvim/build/**",
        ),
    ),
    "guihua.lua": NativeBuild(
        command="make -C lua/fzy",
        stamp="lua/fzy/.sync-build-commit",
        artifact_glob="lua/fzy/static/libfzy-*.so",
        protects=(
            "/guihua.lua/lua/fzy/static/libfzy-*.so",
            "/guihua.lua/lua/fzy/src/match.o",
            "/guihua.lua/lua/fzy/.sync-build-commit",
        ),
    ),
}

# Preserve remote arch-specific fzf binaries managed outside plugin sync.
_RSYNC_PROTECT = (
    "/fzf/bin/",
    "/fzf/bin/**",
    *(pattern for spec in _NATIVE_BUILDS.values() for pattern in spec.protects),
)
_RSYNC_EXCLUDE = ("/fzf/bin/",)

_REMOTE_BUILD_SH = r"""
set -eu
build_one() {
  name=$1 commit=$2 stamp=$3 artifact_glob=$4 cmd=$5
  [ -d "$HOME/plugged/$name" ] || return 0
  cd "$HOME/plugged/$name"
  if [ -f "$stamp" ] && [ "$(cat "$stamp")" = "$commit" ] && ls $artifact_glob >/dev/null 2>&1; then
    return 0
  fi
  if ! command -v make >/dev/null 2>&1 || ( ! command -v cc >/dev/null 2>&1 && ! command -v gcc >/dev/null 2>&1 ); then
    printf 'warning: skip native build for %s (missing make or C compiler)\n' "$name" >&2
    return 0
  fi
  printf 'build %s on %s...\n' "$name" "$(uname -m)"
  sh -c "$cmd"
  mkdir -p "$(dirname "$stamp")"
  printf '%s\n' "$commit" > "$stamp"
}
"""


def _git_head(repo: Path) -> str:
    return subprocess.check_output(
        ["git", "-C", str(repo), "rev-parse", "HEAD"],
        text=True,
    ).strip()


def _export_repo(repo: Path, destination: Path) -> None:
    staging = destination.with_name(f".{destination.name}.tmp")
    if staging.exists():
        shutil.rmtree(staging)
    staging.mkdir(parents=True)
    try:
        archive = subprocess.Popen(
            ["git", "-C", str(repo), "archive", "--format=tar", "HEAD"],
            stdout=subprocess.PIPE,
        )
        extract = subprocess.Popen(
            ["tar", "-xf", "-", "-C", str(staging)],
            stdin=archive.stdout,
        )
        assert archive.stdout is not None
        archive.stdout.close()
        extract_code = extract.wait()
        archive_code = archive.wait()
        if archive_code != 0 or extract_code != 0:
            raise RuntimeError(f"failed to archive {repo}")
        if destination.exists():
            shutil.rmtree(destination)
        staging.replace(destination)
    finally:
        if staging.exists():
            shutil.rmtree(staging)


def _stage_repos(
    repos: dict[str, Path], stage_dir: Path, manifest_path: Path, jobs: int
) -> dict[str, str]:
    stage_dir.mkdir(parents=True, exist_ok=True)
    previous: dict[str, str] = {}
    if manifest_path.is_file():
        try:
            previous = json.loads(manifest_path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            previous = {}

    with ThreadPoolExecutor(max_workers=jobs) as pool:
        commits = dict(
            pool.map(lambda item: (item[0], _git_head(item[1])), repos.items())
        )

    to_export = [
        (name, path)
        for name, path in repos.items()
        if previous.get(name) != commits[name] or not (stage_dir / name).is_dir()
    ]
    if to_export:
        print(f"staging {len(to_export)}/{len(repos)} plugin(s)...", flush=True)
        with ThreadPoolExecutor(max_workers=jobs) as pool:
            list(
                pool.map(
                    lambda item: _export_repo(item[1], stage_dir / item[0]), to_export
                )
            )

    active = set(repos)
    for child in list(stage_dir.iterdir()):
        if child.name not in active:
            if child.is_dir() and not child.is_symlink():
                shutil.rmtree(child)
            else:
                child.unlink()

    manifest_path.write_text(
        json.dumps(commits, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    return commits


def _collect_local_plugins(plugged_dir: Path, excludes: set[str]) -> dict[str, Path]:
    if not plugged_dir.is_dir():
        raise RuntimeError(f"local plugin directory not found: {plugged_dir}")
    repos: dict[str, Path] = {}
    for entry in sorted(plugged_dir.iterdir()):
        if not entry.is_dir() or entry.name.startswith(".") or entry.name in excludes:
            continue
        if not (entry / ".git").exists():
            print(f"skip non-git directory: {entry.name}", file=sys.stderr, flush=True)
            continue
        repos[entry.name] = entry
    return repos


def _rsync_tree(
    source: Path,
    target: str,
    remote_dir: str,
    *,
    dry_run: bool,
    excludes: tuple[str, ...] = (),
    protects: tuple[str, ...] = (),
) -> None:
    command = [
        "rsync",
        "-az",
        "--delete",
        "--info=stats2,progress2",
        "-e",
        "ssh",
        "--rsync-path",
        f'mkdir -p -- "$HOME"/{shlex.quote(remote_dir)} && exec rsync',
    ]
    if dry_run:
        command.append("--dry-run")
        command.append("--itemize-changes")
    for pattern in protects:
        command.extend(["--filter", f"P {pattern}"])
    for pattern in excludes:
        command.extend(["--exclude", pattern])
    command.extend([str(source) + "/", f"{target}:{remote_dir}/"])
    subprocess.run(command, check=True)


def _build_remote_native_plugins(target: str, commits: dict[str, str]) -> None:
    calls = [
        shlex.join(
            ["build_one", name, commit, spec.stamp, spec.artifact_glob, spec.command]
        )
        for name, spec in _NATIVE_BUILDS.items()
        if (commit := commits.get(name))
    ]
    if not calls:
        return
    script = _REMOTE_BUILD_SH + "\n" + "\n".join(calls) + "\n"
    subprocess.run(["ssh", "-T", target, shlex.join(["sh", "-c", script])], check=True)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", help="SSH target, e.g. user@host or host alias")
    parser.add_argument(
        "--plugged-dir",
        type=Path,
        default=_LOCAL_PLUGGED,
        help=f"local plugin root (default: {_LOCAL_PLUGGED})",
    )
    parser.add_argument(
        "--lazy-dir",
        type=Path,
        default=_LOCAL_LAZY,
        help=f"local lazy.nvim repo (default: {_LOCAL_LAZY})",
    )
    parser.add_argument(
        "--cache-dir",
        type=Path,
        default=_DEFAULT_CACHE,
        help=f"local staging cache (default: {_DEFAULT_CACHE})",
    )
    parser.add_argument(
        "--exclude",
        action="append",
        default=[],
        help="additional plugin directory name to exclude (repeatable)",
    )
    parser.add_argument(
        "--no-default-excludes",
        action="store_true",
        help="do not apply the built-in exclude list",
    )
    parser.add_argument(
        "--skip-build",
        action="store_true",
        help="skip building native C plugins on the remote host",
    )
    parser.add_argument(
        "--dry-run",
        "-n",
        action="store_true",
        help="preview remote changes without modifying remote files or building",
    )
    parser.add_argument(
        "--jobs",
        type=int,
        default=8,
        help="parallel git-archive workers (default: 8)",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    if args.jobs < 1:
        print("error: --jobs must be positive", file=sys.stderr)
        return 2
    for tool in ("git", "tar", "rsync", "ssh"):
        if not shutil.which(tool):
            print(f"error: required command not found: {tool}", file=sys.stderr)
            return 1

    try:
        excludes = set(args.exclude)
        if not args.no_default_excludes:
            excludes |= DEFAULT_EXCLUDES
        cache_dir = args.cache_dir.expanduser()
        cache_dir.mkdir(parents=True, exist_ok=True)

        repos = _collect_local_plugins(args.plugged_dir.expanduser(), excludes)
        plugged_stage = cache_dir / "plugged"
        commits = _stage_repos(
            repos, plugged_stage, cache_dir / "plugged-manifest.json", args.jobs
        )

        print(f"sync {len(repos)} plugin(s) -> {args.target}:~/plugged/", flush=True)
        _rsync_tree(
            plugged_stage,
            args.target,
            "plugged",
            dry_run=args.dry_run,
            excludes=_RSYNC_EXCLUDE,
            protects=_RSYNC_PROTECT,
        )

        lazy_dir = args.lazy_dir.expanduser()
        if (lazy_dir / ".git").exists():
            lazy_stage_root = cache_dir / "lazy"
            _stage_repos(
                {"lazy.nvim": lazy_dir},
                lazy_stage_root,
                cache_dir / "lazy-manifest.json",
                1,
            )
            print(
                f"sync lazy.nvim -> {args.target}:~/.local/share/nvim/lazy/lazy.nvim/",
                flush=True,
            )
            _rsync_tree(
                lazy_stage_root / "lazy.nvim",
                args.target,
                ".local/share/nvim/lazy/lazy.nvim",
                dry_run=args.dry_run,
            )

        if not args.dry_run and not args.skip_build:
            _build_remote_native_plugins(args.target, commits)
        return 0
    except (OSError, RuntimeError, subprocess.CalledProcessError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
