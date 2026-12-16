#!/bin/bash
# The alternative can be bob, neovim version manager https://github.com/MordechaiHadad/bob

set -e

INSTALL_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$INSTALL_DIR/git.sh"

PYTHON=/usr/bin/python3
CMAKE=${CMAKE:-cmake}
commit=$1
JOBS=${JOBS:-4}
if ! [[ $JOBS =~ ^[1-4]$ ]]; then
	echo "JOBS must be between 1 and 4" >&2
	exit 2
fi

# Zig and the LTO linker size their own worker pools from the available CPUs.
"$PYTHON" - "$$" "$JOBS" <<'PYTHON'
import os
import sys

pid, jobs = map(int, sys.argv[1:])
os.sched_setaffinity(pid, sorted(os.sched_getaffinity(pid))[:jobs])
PYTHON
export CMAKE_BUILD_PARALLEL_LEVEL=$JOBS
echo "Building Neovim and its dependencies with up to $JOBS parallel jobs"

# $SUDO apt-get -y install ninja-build gettext libtool libtool-bin autoconf automake cmake g++ pkg-config unzip
# $PYTHON -m pip install -U neovim

_seed_zig_cache() {
	local list=$1
	local work_dir=$2
	local package_url
	while IFS= read -r package_url; do
		[ -n "$package_url" ] || continue
		local pkg_dir="$work_dir/pkg"
		local pkg_archive="$work_dir/pkg.tar.gz"
		rm -rf "$pkg_dir"
		mkdir -p "$pkg_dir"
		curl --fail --location --silent --show-error --output "$pkg_archive" "$package_url"
		tar -xf "$pkg_archive" -C "$pkg_dir"
		local root
		root=$(find "$pkg_dir" -mindepth 1 -maxdepth 1 -type d | head -n1)
		[ -n "$root" ] || root="$pkg_dir"
		# Populate zig's package cache; zig's HTTP client does not use the
		# environmental proxy, so fetch the tarballs with curl instead.
		zig fetch "$root" >/dev/null
	done <"$list"
}

_prepare_ghostty() {
	local work_dir=$1
	local url
	url=$(awk '$1 == "GHOSTTY_URL" { print $2; exit }' cmake.deps/deps.txt 2>/dev/null)
	[ -n "$url" ] || return 0

	local archive="$work_dir/ghostty.tar.gz"
	mkdir -p "$work_dir/ghostty"
	curl --fail --location --silent --show-error --output "$archive" "$url"
	tar -xf "$archive" -C "$work_dir/ghostty"

	local src
	src=$(find "$work_dir/ghostty" -mindepth 1 -maxdepth 1 -type d | head -n1)
	[ -n "$src" ] || src="$work_dir/ghostty"

	local min_zig
	min_zig=$(sed -n 's/.*minimum_zig_version *= *"\([0-9][0-9.]*\).*/\1/p' "$src/build.zig.zon" 2>/dev/null | head -n1)
	local zig_bin
	zig_bin=$("$INSTALL_DIR/download_zig.sh" "$min_zig")
	PATH="$(dirname "$zig_bin"):$PATH"
	export PATH

	local list="$src/deps/libghostty-vt.txt"
	if [ -f "$list" ]; then
		_seed_zig_cache "$list" "$work_dir"
	fi
}

function _uninstall() {
	if [ -f build/CMakeCache.txt ] && [ -f build/install_manifest.txt ]; then
		$SUDO "$CMAKE" --build build/ --target uninstall
	fi
}

function _install() (
	local work_dir
	work_dir=$(mktemp -d)
	trap 'rm -rf -- "$work_dir"' EXIT
	_prepare_ghostty "$work_dir"
	make -j"$JOBS" CMAKE_BUILD_TYPE=RelWithDebInfo
	$SUDO "$CMAKE" --install build
)

main https://github.com/neovim/neovim.git neovim "$commit"
