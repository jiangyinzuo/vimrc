#!/usr/bin/env bash
set -euo pipefail

version=1.37.0
archive="aria2-$version.tar.xz"
# The upstream release archive includes configure. Digest from Void and FreeBSD packaging.
sha256=60a420ad7085eb616cb6e2bdf0a7206d68ff3d37fb5a956dc44242eb2f79b66b

if [[ $# -eq 1 && ( $1 == -h || $1 == --help ) ]]; then
    cat <<'EOF'
Usage: build_aria2.sh
Environment: PREFIX=$HOME/.local, BUILD_DIR=$HOME/build, JOBS=4

Dependencies (including optional protocol and library support):
  Debian/Ubuntu:
    sudo apt-get install build-essential ca-certificates curl pkg-config xz-utils \
        libssl-dev libssh2-1-dev libc-ares-dev libexpat1-dev zlib1g-dev libsqlite3-dev
  Fedora/openEuler:
    sudo dnf install gcc gcc-c++ make ca-certificates curl pkgconf-pkg-config xz \
        openssl-devel libssh2-devel c-ares-devel expat-devel zlib-devel sqlite-devel
EOF
    exit 0
fi
if [[ $# -ne 0 ]]; then
    printf 'Usage: %s [--help]\n' "$0" >&2
    exit 2
fi

prefix=${PREFIX:-$HOME/.local}
build_dir=${BUILD_DIR:-$HOME/build}
jobs=${JOBS:-4}
if [[ $prefix != /* || $build_dir != /* ]]; then
    echo 'error: PREFIX and BUILD_DIR must be absolute paths' >&2
    exit 2
fi
if [[ ! $jobs =~ ^[1-9][0-9]*$ ]]; then
    echo 'error: JOBS must be a positive integer' >&2
    exit 2
fi

for cmd in curl make pkg-config sha256sum tar xz; do
    if ! command -v "$cmd" >/dev/null; then
        printf 'error: missing %s. Run %s --help for dependencies.\n' "$cmd" "$0" >&2
        exit 1
    fi
done

mkdir -p -- "$build_dir"
work_dir=$(mktemp -d "$build_dir/aria2.XXXXXX")
trap 'rm -rf -- "$work_dir"' EXIT
cd -- "$work_dir"

printf 'Downloading aria2 %s\n' "$version"
curl --fail --location --silent --show-error --proto '=https' --proto-redir '=https' \
    --output "$archive" "https://github.com/aria2/aria2/releases/download/release-$version/$archive"
printf '%s  %s\n' "$sha256" "$archive" | sha256sum --check
tar -xJf "$archive"

cd -- "./aria2-$version"
./configure --prefix="$prefix" --without-gnutls --with-openssl
make -j"$jobs"
make install

"$prefix/bin/aria2c" --version
printf 'Installed: %s/bin/aria2c\nEnsure %s/bin is in PATH.\n' "$prefix" "$prefix"