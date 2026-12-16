#!/bin/bash
# Install a Zig toolchain (>= given version) into ~/.local/opt and ~/.local/bin.

set -e

ZIG_VERSION=${ZIG_VERSION:-0.17.1}

_zig_ge() {
	[ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -n1)" = "$2" ]
}

main() {
	local min_version=${1:-0.0.0}
	if command -v zig >/dev/null 2>&1 && _zig_ge "$(zig version 2>/dev/null)" "$min_version"; then
		command -v zig
		return 0
	fi

	local version=$ZIG_VERSION
	if ! _zig_ge "$version" "$min_version"; then
		version=$min_version
	fi

	local arch
	case "$(uname -m)" in
	x86_64 | amd64) arch=x86_64 ;;
	aarch64 | arm64) arch=aarch64 ;;
	*)
		echo "Unsupported architecture: $(uname -m)" >&2
		return 1
		;;
	esac

	local name="zig-$arch-linux-$version"
	local opt_dir="$HOME/.local/opt"
	local bin_dir="$HOME/.local/bin"
	local dir="$opt_dir/$name"
	if [ ! -x "$dir/zig" ]; then
		mkdir -p "$opt_dir"
		local tarball="$dir.tar.xz"
		curl --fail --location --silent --show-error \
			--output "$tarball" "https://ziglang.org/download/$version/$name.tar.xz"
		tar -xf "$tarball" -C "$opt_dir"
		rm -f "$tarball"
	fi

	mkdir -p "$bin_dir"
	if [ ! -e "$bin_dir/zig" ] || [ -L "$bin_dir/zig" ]; then
		ln -sfn "$dir/zig" "$bin_dir/zig"
		echo "$bin_dir/zig"
	else
		echo "note: $bin_dir/zig exists and is not a symlink; using $dir/zig for this build only" >&2
		echo "$dir/zig"
	fi
}

main "$@"
