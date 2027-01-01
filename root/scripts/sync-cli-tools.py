#!/usr/bin/env python3
"""Download and install CLI & agent-harness binaries to a remote Linux host over SSH."""

from __future__ import annotations

import argparse
import base64
import gzip
import hashlib
import io
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tarfile
import tempfile
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass
from pathlib import Path

_DEFAULT_CACHE = Path.home() / ".cache/cli-tools-sync"
_STAMP_REL = ".local/share/cli-tool-stamps"
_TREE_SITTER_TAG = (
    "v0.25.10"  # Newer ARM64 releases need GLIBC_2.39; servers have 2.38.
)
_NODE_VERSION = "v24.21.0"
_AGY_MANIFEST_BASE = (
    "https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests"
)


@dataclass(frozen=True)
class FileTool:
    """Single executable installed to ~/.local/bin/<name>."""

    name: str
    patterns: tuple[tuple[str, str], ...]
    repo: str = ""
    member_suffix: str = ""  # Local tar extraction; empty for raw/.gz or remote tar.
    remote_tar_member: str = ""  # Transfer compressed tarball and extract on remote.
    gzip_only: bool = False
    tag: str = "latest"
    source: str = "github"  # github | agy


@dataclass(frozen=True)
class BundleTool:
    """Directory bundle atomically installed under $HOME/<dest> with ~/.local/bin symlinks."""

    name: str
    patterns: tuple[tuple[str, str], ...]
    dest: str
    links: tuple[tuple[str, str], ...]
    repo: str = ""
    tag: str = "latest"
    strip_top: bool = False
    source: str = "github"  # github | node
    fzf_scripts: bool = False


Tool = FileTool | BundleTool


def _pattern_for(tool: Tool, arch: str) -> str:
    mapping = dict(tool.patterns)
    if arch not in mapping:
        raise RuntimeError(f"{tool.name}: unsupported remote arch {arch}")
    return mapping[arch]


TOOLS: dict[str, Tool] = {
    tool.name: tool
    for tool in (
        BundleTool(
            name="nvim",
            repo="neovim/neovim",
            tag="nightly",
            patterns=(
                ("x86_64", r"nvim-linux-x86_64\.tar\.gz"),
                ("arm64", r"nvim-linux-arm64\.tar\.gz"),
            ),
            dest=".local/nvim-nightly",
            strip_top=True,
            links=(("nvim", "bin/nvim"),),
        ),
        FileTool(
            name="rg",
            repo="BurntSushi/ripgrep",
            patterns=(
                ("x86_64", r"ripgrep-[0-9][^-]*-x86_64-unknown-linux-musl\.tar\.gz"),
                ("arm64", r"ripgrep-[0-9][^-]*-aarch64-unknown-linux-musl\.tar\.gz"),
            ),
            member_suffix="/rg",
        ),
        FileTool(
            name="fd",
            repo="sharkdp/fd",
            patterns=(
                ("x86_64", r"fd-v?[0-9][^-]*-x86_64-unknown-linux-musl\.tar\.gz"),
                ("arm64", r"fd-v?[0-9][^-]*-aarch64-unknown-linux-musl\.tar\.gz"),
            ),
            member_suffix="/fd",
        ),
        FileTool(
            name="delta",
            repo="dandavison/delta",
            patterns=(
                ("x86_64", r"delta-[0-9][^-]*-x86_64-unknown-linux-musl\.tar\.gz"),
                ("arm64", r"delta-[0-9][^-]*-aarch64-unknown-linux-gnu\.tar\.gz"),
            ),
            member_suffix="/delta",
        ),
        BundleTool(
            name="fzf",
            repo="junegunn/fzf",
            patterns=(
                ("x86_64", r"fzf-[0-9][^-]*-linux_amd64\.tar\.gz"),
                ("arm64", r"fzf-[0-9][^-]*-linux_arm64\.tar\.gz"),
            ),
            dest="plugged/fzf/bin",
            links=(("fzf", "fzf"),),
            fzf_scripts=True,
        ),
        FileTool(
            name="tmux",
            repo="tmux/tmux-builds",
            patterns=(
                ("x86_64", r"tmux-[0-9][^-]*-linux-x86_64\.tar\.gz"),
                ("arm64", r"tmux-[0-9][^-]*-linux-arm64\.tar\.gz"),
            ),
            member_suffix="/tmux",
        ),
        FileTool(
            name="tree-sitter",
            repo="tree-sitter/tree-sitter",
            tag=_TREE_SITTER_TAG,
            patterns=(
                ("x86_64", r"tree-sitter-linux-x64\.gz"),
                ("arm64", r"tree-sitter-linux-arm64\.gz"),
            ),
            gzip_only=True,
        ),
        FileTool(
            name="gh",
            repo="cli/cli",
            patterns=(
                ("x86_64", r"gh_[0-9]+\.[0-9]+\.[0-9]+_linux_amd64\.tar\.gz"),
                ("arm64", r"gh_[0-9]+\.[0-9]+\.[0-9]+_linux_arm64\.tar\.gz"),
            ),
            member_suffix="/bin/gh",
        ),
        BundleTool(
            name="node",
            source="node",
            patterns=(
                ("x86_64", f"node-{_NODE_VERSION}-linux-x64.tar.xz"),
                ("arm64", f"node-{_NODE_VERSION}-linux-arm64.tar.xz"),
            ),
            dest=".local/node",
            strip_top=True,
            links=(("node", "bin/node"), ("npm", "bin/npm"), ("npx", "bin/npx")),
        ),
        BundleTool(
            name="codex",
            repo="openai/codex",
            patterns=(
                ("x86_64", r"codex-package-x86_64-unknown-linux-musl\.tar\.gz"),
                ("arm64", r"codex-package-aarch64-unknown-linux-musl\.tar\.gz"),
            ),
            dest=".local/codex",
            links=(("codex", "bin/codex"),),
        ),
        FileTool(
            name="omp",
            repo="can1357/oh-my-pi",
            patterns=(
                ("x86_64", r"omp-linux-x64"),
                ("arm64", r"omp-linux-arm64"),
            ),
        ),
        FileTool(
            name="agy",
            source="agy",
            patterns=(
                ("x86_64", "linux_amd64"),
                ("arm64", "linux_arm64"),
            ),
            remote_tar_member="antigravity",
        ),
    )
}

_REMOTE_INSTALL_SH = r"""
set -eu
mode=$1 tool=$2 expected=$3 dest=$4; shift 4
mkdir -p "$HOME/.local/bin" "$HOME/.local/share/cli-tool-stamps"
stage=$(mktemp -d "$HOME/.local/.cli-tool.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT

cat > "$stage/payload"
actual=$(sha256sum "$stage/payload" | cut -d ' ' -f 1)
if [ "$actual" != "$expected" ]; then
  printf 'error: %s remote SHA-256 mismatch (expected %s, got %s)\n' "$tool" "$expected" "$actual" >&2
  exit 1
fi

target="$HOME/$dest"
mkdir -p "$(dirname "$target")"
if [ "$mode" = file ]; then
  member=${1:-}
  if [ -n "$member" ]; then
    mkdir -p "$stage/dir"
    tar -xf "$stage/payload" -C "$stage/dir" -- "$member"
    src="$stage/dir/$member"
    test -f "$src" || {
      printf 'error: %s missing extracted file %s\n' "$tool" "$member" >&2; exit 1
    }
  else
    src="$stage/payload"
  fi
  chmod 755 "$src"
  mv -fT -- "$src" "$target"
else
  strip=$1; shift
  mkdir -p "$stage/dir"
  tar -xf "$stage/payload" -C "$stage/dir" ${strip:+--strip-components=1}
  for spec in "$@"; do
    test -x "$stage/dir/${spec#*=}" || {
      printf 'error: %s missing executable %s\n' "$tool" "${spec#*=}" >&2; exit 1
    }
  done
  [ ! -e "$target" ] && [ ! -L "$target" ] || mv -- "$target" "$stage/prev"
  mv -- "$stage/dir" "$target"
  for spec in "$@"; do
    ln -sfn "$target/${spec#*=}" "$HOME/.local/bin/${spec%%=*}"
  done
fi
printf '%s\n' "$expected" > "$HOME/.local/share/cli-tool-stamps/$tool.sha256"
"""


def _sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def _hash_file(path: Path, algorithm: str = "sha256") -> str:
    digest = hashlib.new(algorithm)
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _sha256_file(path: Path) -> str:
    return _hash_file(path, "sha256")


def _atomic_write(path: Path, data: bytes) -> None:
    fd, tmp_name = tempfile.mkstemp(prefix=path.name + ".tmp.", dir=path.parent)
    os.close(fd)
    tmp = Path(tmp_name)
    try:
        tmp.write_bytes(data)
        tmp.replace(path)
    finally:
        tmp.unlink(missing_ok=True)


def _prune_cache(tool_cache: Path, keep: set[Path]) -> None:
    for child in tool_cache.iterdir():
        if child not in keep and child.is_file() and ".tmp." not in child.name:
            child.unlink(missing_ok=True)


def _detect_remote_arch(target: str) -> str:
    result = subprocess.run(
        ["ssh", "-T", target, "uname -s && uname -m"],
        capture_output=True,
        text=True,
        check=False,
    )
    if result.returncode != 0:
        raise RuntimeError(
            f"failed to detect remote platform on {target}: {result.stderr.strip()}"
        )
    lines = [
        line.strip().lower() for line in result.stdout.splitlines() if line.strip()
    ]
    if len(lines) < 2 or lines[-2] != "linux":
        raise RuntimeError(f"only Linux targets are supported (got {lines!r})")
    arch = {"x86_64": "x86_64", "aarch64": "arm64", "arm64": "arm64"}.get(lines[-1])
    if arch is None:
        raise RuntimeError(f"unsupported remote arch: {lines[-1]}")
    return arch


def _fetch_text(url: str, *, gh_endpoint: str | None = None) -> str:
    gh = shutil.which("gh")
    if gh and gh_endpoint:
        result = subprocess.run(
            [gh, "api", "--hostname", "github.com", gh_endpoint],
            capture_output=True,
            text=True,
            env={
                **os.environ,
                "GH_PROMPT_DISABLED": "1",
                "GH_NO_UPDATE_NOTIFIER": "1",
            },
            check=False,
        )
        if result.returncode == 0:
            return result.stdout
    result = subprocess.run(
        ["curl", "-fsSL", "--connect-timeout", "15", "--max-time", "60", url],
        capture_output=True,
        text=True,
        check=False,
    )
    if result.returncode != 0:
        raise RuntimeError(f"failed to fetch {url}: {result.stderr.strip()}")
    return result.stdout


def _download_verified(
    tool_cache: Path,
    filename: str,
    url: str,
    expected: str,
    *,
    algorithm: str = "sha256",
) -> Path:
    tool_cache.mkdir(parents=True, exist_ok=True)
    path = tool_cache / filename
    if path.is_file() and _hash_file(path, algorithm) == expected:
        return path

    fd, tmp_name = tempfile.mkstemp(prefix=filename + ".tmp.", dir=tool_cache)
    os.close(fd)
    tmp = Path(tmp_name)
    try:
        subprocess.run(
            [
                "curl",
                "-fsSL",
                "--retry",
                "3",
                "--connect-timeout",
                "15",
                "--output",
                str(tmp),
                url,
            ],
            check=True,
        )
        actual = _hash_file(tmp, algorithm)
        if actual != expected:
            raise RuntimeError(
                f"{algorithm.upper()} mismatch for {filename} (expected {expected}, got {actual})"
            )
        tmp.replace(path)
    finally:
        tmp.unlink(missing_ok=True)
    return path


def _extract_file_tool(archive: Path, tool: FileTool) -> tuple[Path, str]:
    extracted = archive.with_name(f"{archive.name}.bin")
    if tool.gzip_only:
        with gzip.open(archive, "rb") as stream:
            data = stream.read()
        if not data:
            raise RuntimeError(f"{tool.name}: empty gzip executable")
    elif tool.member_suffix:
        with tarfile.open(archive, "r:*") as tar:
            matches = [
                member
                for member in tar.getmembers()
                if member.isfile()
                and ("/" + member.name.lstrip("./")).endswith(tool.member_suffix)
            ]
            if len(matches) != 1:
                raise RuntimeError(
                    f"{tool.name}: expected 1 file ending with {tool.member_suffix}, got {len(matches)}"
                )
            stream = tar.extractfile(matches[0])
            assert stream is not None
            data = stream.read()
    else:
        return archive, _sha256_file(archive)

    digest = _sha256_bytes(data)
    if not (extracted.is_file() and _sha256_file(extracted) == digest):
        _atomic_write(extracted, data)
    return extracted, digest


def _pack_fzf_bundle(
    archive: Path, repo: str, tag: str, tool_cache: Path
) -> tuple[Path, str, set[Path]]:
    scripts: dict[str, bytes] = {}
    keep = {archive}
    for script in ("fzf-preview.sh", "fzf-tmux"):
        endpoint = f"repos/{repo}/contents/bin/{script}?ref={tag}"
        info = json.loads(
            _fetch_text(f"https://api.github.com/{endpoint}", gh_endpoint=endpoint)
        )
        script_sha = _sha256_bytes(base64.b64decode(info["content"]))
        script_path = _download_verified(
            tool_cache,
            f"{tag}-{script}",
            f"https://raw.githubusercontent.com/{repo}/{tag}/bin/{script}",
            script_sha,
        )
        keep.add(script_path)
        scripts[script] = script_path.read_bytes()

    with tarfile.open(archive, "r:gz") as tar:
        stream = tar.extractfile(tar.getmember("fzf"))
        assert stream is not None
        fzf_bytes = stream.read()

    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:gz", mtime=0) as bundle:
        for name, content in (
            ("fzf", fzf_bytes),
            ("fzf-preview.sh", scripts["fzf-preview.sh"]),
            ("fzf-tmux", scripts["fzf-tmux"]),
        ):
            info = tarfile.TarInfo(name)
            info.size = len(content)
            info.mode = 0o755
            bundle.addfile(info, io.BytesIO(content))
    bundle_bytes = buf.getvalue()
    bundle_sha = _sha256_bytes(bundle_bytes)
    bundle_path = tool_cache / f"fzf-bundle-{tag}.tar.gz"
    if not (bundle_path.is_file() and _sha256_file(bundle_path) == bundle_sha):
        _atomic_write(bundle_path, bundle_bytes)
    keep.add(bundle_path)
    return bundle_path, bundle_sha, keep


def _prepare_github_tool(tool: Tool, arch: str, cache_root: Path) -> tuple[Path, str]:
    suffix = "latest" if tool.tag == "latest" else f"tags/{tool.tag}"
    endpoint = f"repos/{tool.repo}/releases/{suffix}"
    release = json.loads(
        _fetch_text(f"https://api.github.com/{endpoint}", gh_endpoint=endpoint)
    )
    pattern = _pattern_for(tool, arch)
    matches = [
        asset
        for asset in release.get("assets", [])
        if re.fullmatch(pattern, asset.get("name", ""))
    ]
    if len(matches) != 1:
        raise RuntimeError(
            f"{tool.name}: expected 1 asset matching {pattern}, got {len(matches)}"
        )
    asset = matches[0]
    digest = asset.get("digest") or ""
    if not digest.startswith("sha256:"):
        raise RuntimeError(f"{tool.name}: asset {asset['name']} lacks SHA-256 digest")
    expected = digest.split(":", 1)[1].lower()
    tool_cache = cache_root / arch / tool.name
    archive = _download_verified(
        tool_cache, asset["name"], asset["browser_download_url"], expected
    )

    if isinstance(tool, FileTool):
        payload, sha = _extract_file_tool(archive, tool)
        _prune_cache(tool_cache, {archive, payload})
        return payload, sha
    if tool.fzf_scripts:
        bundle_path, bundle_sha, keep = _pack_fzf_bundle(
            archive, tool.repo, release["tag_name"], tool_cache
        )
        _prune_cache(tool_cache, keep)
        return bundle_path, bundle_sha
    _prune_cache(tool_cache, {archive})
    return archive, expected


def _prepare_node(tool: BundleTool, arch: str, cache_root: Path) -> tuple[Path, str]:
    filename = _pattern_for(tool, arch)
    base_url = f"https://nodejs.org/dist/{_NODE_VERSION}/"
    sums = _fetch_text(base_url + "SHASUMS256.txt")
    matches = [
        line.split()[0].lower()
        for line in sums.splitlines()
        if len(line.split()) == 2 and line.split()[1] == filename
    ]
    if len(matches) != 1:
        raise RuntimeError(f"node: checksum not found for {filename}")
    tool_cache = cache_root / arch / tool.name
    path = _download_verified(tool_cache, filename, base_url + filename, matches[0])
    _prune_cache(tool_cache, {path})
    return path, matches[0]


def _prepare_agy(tool: FileTool, arch: str, cache_root: Path) -> tuple[Path, str]:
    platform = _pattern_for(tool, arch)
    manifest = json.loads(_fetch_text(f"{_AGY_MANIFEST_BASE}/{platform}.json"))
    version = manifest.get("version") or ""
    url = manifest.get("url") or ""
    expected_sha512 = (manifest.get("sha512") or "").lower()
    if not version or not url or not expected_sha512:
        raise RuntimeError(f"agy: malformed manifest for {platform}")
    ext = ".tar.gz" if ".tar.gz" in url else ""
    filename = f"agy-{version}-{platform}{ext}"
    tool_cache = cache_root / arch / tool.name
    archive = _download_verified(
        tool_cache, filename, url, expected_sha512, algorithm="sha512"
    )
    _prune_cache(tool_cache, {archive})
    return archive, _sha256_file(archive)


def _prepare_tool(tool: Tool, arch: str, cache_root: Path) -> tuple[Path, str]:
    if isinstance(tool, BundleTool) and tool.source == "node":
        return _prepare_node(tool, arch, cache_root)
    if isinstance(tool, FileTool) and tool.source == "agy":
        return _prepare_agy(tool, arch, cache_root)
    return _prepare_github_tool(tool, arch, cache_root)


def _remote_stamps(target: str, names: list[str]) -> dict[str, str]:
    quoted = " ".join(shlex.quote(name) for name in names)
    script = (
        f'd="$HOME/{_STAMP_REL}"; '
        f"for n in {quoted}; do "
        'if [ -f "$d/$n.sha256" ]; then printf "%s=%s\\n" "$n" "$(cat "$d/$n.sha256")"; fi; '
        "done"
    )
    result = subprocess.run(
        ["ssh", "-T", target, script], capture_output=True, text=True, check=False
    )
    if result.returncode != 0:
        raise RuntimeError(
            f"failed to query remote stamps on {target}: {result.stderr.strip()}"
        )
    return {
        name.strip(): value.strip().lower()
        for line in result.stdout.splitlines()
        if "=" in line
        for name, value in (line.split("=", 1),)
    }


def _install_remote(target: str, tool: Tool, payload: Path, sha256: str) -> None:
    if isinstance(tool, FileTool):
        member = (
            tool.remote_tar_member
            if tool.remote_tar_member
            and payload.name.endswith((".tar.gz", ".tgz", ".tar.xz"))
            else ""
        )
        args = ["file", tool.name, sha256, f".local/bin/{tool.name}", member]
    else:
        args = [
            "bundle",
            tool.name,
            sha256,
            tool.dest,
            "1" if tool.strip_top else "",
            *(f"{link}={rel}" for link, rel in tool.links),
        ]
    remote_cmd = shlex.join(["sh", "-c", _REMOTE_INSTALL_SH, "cli-tool-install", *args])
    with payload.open("rb") as stream:
        subprocess.run(["ssh", "-T", target, remote_cmd], stdin=stream, check=True)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "target", nargs="?", help="SSH target, e.g. user@host or host alias"
    )
    parser.add_argument(
        "--tool",
        action="append",
        choices=sorted(TOOLS),
        help="sync only selected tool(s) (repeatable; default: all)",
    )
    parser.add_argument(
        "--list", action="store_true", help="list supported tool names and exit"
    )
    parser.add_argument(
        "--cache-dir",
        type=Path,
        default=_DEFAULT_CACHE,
        help=f"local cache directory (default: {_DEFAULT_CACHE})",
    )
    parser.add_argument(
        "--jobs", type=int, default=6, help="parallel local downloads (default: 6)"
    )
    parser.add_argument(
        "--force",
        action="store_true",
        help="reinstall on remote even if the SHA-256 stamp matches",
    )
    args = parser.parse_args()
    if not args.list and not args.target:
        parser.error("target is required unless --list is specified")
    if args.jobs < 1:
        parser.error("--jobs must be positive")
    return args


def main() -> int:
    args = parse_args()
    if args.list:
        for name in TOOLS:
            print(name)
        return 0
    for tool in ("ssh", "curl"):
        if not shutil.which(tool):
            print(f"error: required command not found: {tool}", file=sys.stderr)
            return 1

    selected = [TOOLS[name] for name in (args.tool or list(TOOLS))]
    try:
        arch = _detect_remote_arch(args.target)
        print(f"remote platform: linux/{arch}", flush=True)
        cache_root = args.cache_dir.expanduser()
        prepared: dict[str, tuple[Path, str]] = {}
        failures: list[str] = []
        with ThreadPoolExecutor(max_workers=args.jobs) as pool:
            futures = {
                pool.submit(_prepare_tool, tool, arch, cache_root): tool.name
                for tool in selected
            }
            for future in as_completed(futures):
                name = futures[future]
                try:
                    payload, sha = future.result()
                    prepared[name] = (payload, sha)
                    print(f"ready {name}: {payload.name} ({sha[:12]})", flush=True)
                except (
                    OSError,
                    RuntimeError,
                    ValueError,
                    tarfile.TarError,
                    subprocess.CalledProcessError,
                ) as exc:
                    failures.append(f"{name}: {exc}")
        if failures:
            raise RuntimeError("download failed:\n  " + "\n  ".join(failures))

        stamps = (
            {}
            if args.force
            else _remote_stamps(args.target, [tool.name for tool in selected])
        )
        for tool in selected:
            payload, sha = prepared[tool.name]
            if not args.force and stamps.get(tool.name) == sha:
                print(f"skip {tool.name} (up-to-date on {args.target})", flush=True)
                continue
            print(f"install {tool.name} -> {args.target}", flush=True)
            _install_remote(args.target, tool, payload, sha)
        return 0
    except (OSError, RuntimeError, subprocess.CalledProcessError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
