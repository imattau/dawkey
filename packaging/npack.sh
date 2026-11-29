#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-or-later
# shellcheck shell=bash
# The npack CLI (imattau/npack), which builds and publishes the .npk. npack is
# not on crates.io, so this unpacks its bootstrap Debian package: it needs only
# ar (binutils), tar with zstd support (zstd) and curl, so it also runs where
# dpkg isn't installed. Bumping npack means bumping both values here; npack's
# SHA256SUMS lists only the .npk files, so the .deb's hash is pinned.

NPACK_VERSION=0.11.6
NPACK_DEB_SHA256=585ff8e7b809f196b2a4c610d315654d34a5a8a0ce7194d2298d2c363735c327

# install_npack DIR: download and unpack the npack CLI into DIR and print the
# path of the binary.
install_npack() {
    local dir=$1 version=${NPACK_VERSION} url file root
    command -v ar >/dev/null || {
        echo "install_npack needs ar (binutils) to unpack the npack .deb" >&2
        return 1
    }
    url="https://github.com/imattau/npack/releases/download/v$version/npack_${version}_amd64.deb"
    file="$dir/npack_$version.deb"
    root="$dir/npack_$version"
    mkdir -p "$root"
    curl --fail --silent --show-error --location --retry 3 --output "$file" "$url"
    echo "$NPACK_DEB_SHA256  $file" | sha256sum --check --quiet -
    ar p "$file" data.tar.zst | tar --zstd --extract --directory "$root"
    echo "$root/usr/bin/npack"
}
