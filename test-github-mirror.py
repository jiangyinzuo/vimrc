#!/usr/bin/env python3
"""Measure shallow GitHub clone speed through several mirror endpoints."""

import argparse
import json
import os
import signal
import subprocess
import tempfile
import time
from contextlib import suppress
from pathlib import Path

DEFAULT_MIRRORS = (
    "github=https://github.com",
)


def parse_mirror(spec):
    name, separator, prefix = spec.partition("=")
    if not separator or not name or not prefix.startswith(("http://", "https://")):
        raise argparse.ArgumentTypeError(
            "mirror must use NAME=HTTP_URL, for example github=https://github.com"
        )
    return name, prefix.rstrip("/")


def clone_url(prefix, repository):
    return f"{prefix}/{repository.strip('/')}.git"


def measure(name, prefix, repository, timeout):
    url = clone_url(prefix, repository)
    started = time.monotonic()
    with tempfile.TemporaryDirectory(prefix="github-mirror-") as temporary_dir:
        destination = Path(temporary_dir) / "repo"
        try:
            with subprocess.Popen(
                [
                    "git",
                    "clone",
                    "--depth=1",
                    "--single-branch",
                    "--no-tags",
                    "--quiet",
                    url,
                    str(destination),
                ],
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
                start_new_session=True,
            ) as clone:
                try:
                    stdout, stderr = clone.communicate(timeout=timeout)
                except (subprocess.TimeoutExpired, KeyboardInterrupt):
                    # Git may still have a remote-https helper running.
                    with suppress(ProcessLookupError):
                        os.killpg(clone.pid, signal.SIGKILL)
                    raise
        except subprocess.TimeoutExpired:
            return {"name": name, "url": url, "error": f"timeout after {timeout:g}s"}
        except OSError as error:
            return {"name": name, "url": url, "error": f"{type(error).__name__}: {error}"}

        elapsed = time.monotonic() - started
        if clone.returncode != 0:
            detail = (stderr or stdout).strip().splitlines()
            return {
                "name": name,
                "url": url,
                "elapsed_seconds": round(elapsed, 3),
                "error": detail[-1] if detail else f"git exited with {clone.returncode}",
            }

        size_bytes = sum(path.stat().st_size for path in destination.rglob("*") if path.is_file())
        speed_mib = size_bytes / 1024 / 1024 / elapsed if elapsed else 0
        return {
            "name": name,
            "url": url,
            "elapsed_seconds": round(elapsed, 3),
            "size_mib": round(size_bytes / 1024 / 1024, 3),
            "average_mib_per_second": round(speed_mib, 3),
        }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--repository",
        default="octocat/Hello-World",
        help="GitHub repository in OWNER/NAME form (default: %(default)s)",
    )
    parser.add_argument(
        "--mirror",
        dest="mirrors",
        action="append",
        type=parse_mirror,
        metavar="NAME=URL",
        help="mirror URL prefix, repeatable; overrides the built-in list",
    )
    parser.add_argument(
        "--timeout",
        type=float,
        default=30,
        help="timeout for each clone in seconds (default: %(default)s)",
    )
    parser.add_argument("--json", action="store_true", help="print machine-readable JSON")
    args = parser.parse_args()
    if args.timeout <= 0:
        parser.error("--timeout must be positive")
    if not args.repository.strip("/") or "/" not in args.repository.strip("/"):
        parser.error("--repository must use OWNER/NAME form")

    mirror_specs = args.mirrors or [parse_mirror(spec) for spec in DEFAULT_MIRRORS]
    results = [measure(name, prefix, args.repository, args.timeout) for name, prefix in mirror_specs]

    if args.json:
        print(json.dumps(results, ensure_ascii=False, indent=2))
    else:
        print(f"Repository: {args.repository}")
        for result in results:
            if "error" in result:
                print(f"{result['name']:<12} FAIL  {result['error']}")
            else:
                print(
                    f"{result['name']:<12} {result['elapsed_seconds']:>7.3f}s  "
                    f"{result['size_mib']:>7.3f} MiB  "
                    f"{result['average_mib_per_second']:>7.3f} MiB/s"
                )

    return 0 if any("error" not in result for result in results) else 1


if __name__ == "__main__":
    raise SystemExit(main())
