#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-or-later
# Builds dist/dawkey-<version>-linux-<arch>.npk and its standalone manifest
# from the tarball packaging/build-tarball.sh made, so the .npk ships the same
# binary as the .deb (pack it in the same container, after build-tarball.sh).
# Needs curl, ar (binutils), zstd and jq.
#
# NPACK_PUBLISHER is the npack publisher (an npub) that signs the release. It
# is written into the archive's .npack/manifest.json, so it has to be known
# here: a tag build refuses to go on without it, while a local or manual build
# uses a placeholder (that .npk is installable by file, but never published).

source packaging/lib.sh
source packaging/npack.sh

check_tag

# build-npk.sh also runs outside a full container setup.
command -v jq >/dev/null || apt-get install -y -q --no-install-recommends jq
command -v zstd >/dev/null || apt-get install -y -q --no-install-recommends zstd

version=$(dawkey_version)
arch=$(uname -m)
tarball="dist/dawkey-$version-$arch.tar.zst"
artifact="dawkey-$version-linux-$arch.npk"
manifest="dist/dawkey-$version.manifest.json"
repo=${GITHUB_REPOSITORY:-imattau/dawkey}
publisher=${NPACK_PUBLISHER:-}
if [[ -z $publisher ]]; then
    if [[ ${GITHUB_REF_TYPE:-} == tag ]]; then
        echo "NPACK_PUBLISHER is not set: a tagged release needs the publisher's npub" >&2
        exit 1
    fi
    publisher=manual-test-publisher
fi

if [[ ! -f $tarball ]]; then
    echo "missing $tarball: run packaging/build-tarball.sh first" >&2
    exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
root="$work/root"
mkdir -p "$root"
tar --extract --zstd --file "$tarball" --directory "$root" --strip-components=1

npack=$(install_npack "$work")

# The libraries the binary links against, plus the two it opens at run time
# (Vulkan and Wayland are loaded rather than linked, which is also why the .deb
# names them by hand).
runtime_requires=$(
    {
        "$npack" inspect "$root/bin/dawkey" | sed -n 's/^needed: //p'
        printf '%s\n' libwayland-client.so.0 libvulkan.so.1
    } | grep -v '^none$' | grep -v '^$' | sort -u | jq -R . | jq -s .
)

# The store listing shows the tag's screenshots; a local build has none.
screenshots='[]'
if [[ -n ${GITHUB_REF_NAME:-} ]]; then
    screenshots=$(jq -n --arg base "https://raw.githubusercontent.com/$repo/$GITHUB_REF_NAME/screenshots" \
        '["Arrangement.png", "Mixer.png", "Piano-Roll.png"] | map($base + "/" + .)')
fi

mkdir -p "$root/.npack"
jq -n \
    --arg publisher "$publisher" \
    --arg version "$version" \
    --arg arch "$arch" \
    --arg artifact "$artifact" \
    --arg date "$(date -u +%F)" \
    --argjson runtime_requires "$runtime_requires" \
    --argjson screenshots "$screenshots" \
    '{
        publisher: $publisher,
        name: "dawkey",
        version: $version,
        artifact: $artifact,
        sha256: "",
        dependencies: [],
        conflicts: [],
        os: "linux",
        arch: $arch,
        format: "npk",
        runtime_requires: $runtime_requires,
        provides: [],
        post_install: [],
        app: {
            summary: "Record, arrange and mix audio and MIDI on Wayland",
            description: "Dawkey records, arranges and mixes audio and MIDI, hosts CLAP, LV2 and VST3 plugins, and can be driven by AI assistants over its built-in MCP server. It runs on Wayland and plays through PipeWire.",
            homepage: "https://github.com/imattau/dawkey",
            license: "AGPL-3.0-or-later",
            categories: ["AudioVideo", "Audio", "Music", "Sequencer", "Midi"],
            icon: "share/icons/hicolor/scalable/apps/dawkey.svg",
            desktop_file: "share/applications/dawkey.desktop",
            screenshots: $screenshots,
            release_date: $date
        }
    }' > "$root/.npack/manifest.json"

mkdir -p dist
"$npack" pack "$root" --output "dist/$artifact" --strict
"$npack" manifest "dist/$artifact" --output "$manifest"
"$npack" verify "$manifest"
"$npack" inspect "dist/$artifact"
