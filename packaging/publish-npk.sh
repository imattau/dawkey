#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-or-later
# Publishes a release's .npk to Nostr: packaging/publish-npk.sh TAG
#
# Downloads the release's .npk, its standalone manifest and SHA256SUMS with gh,
# checks them, and signs the package with npack. The artifact stays where it
# is: the release asset URL is the primary download location npack publishes,
# and the icon is the tagged packaging/dawkey.svg, so nothing is uploaded to a
# Blossom server unless NPACK_BLOSSOM_SERVERS names one.
#
# Needs:
#   NPACK_SECRET_KEY       the publisher's secret key (32-byte hex or nsec1...)
#   NPACK_RELAYS           one wss:// URL per line
#   NPACK_BLOSSOM_SERVERS  optional, one https:// URL per line
#   gh, authenticated (GH_TOKEN in Actions)
source packaging/npack.sh

tag=${1:?usage: packaging/publish-npk.sh TAG (e.g. v0.1.6)}
: "${NPACK_SECRET_KEY:?set NPACK_SECRET_KEY to the publisher's secret key (hex or nsec1...)}"
if [[ -z ${NPACK_RELAYS:-} ]]; then
    echo "set NPACK_RELAYS to at least one wss:// relay" >&2
    exit 1
fi
repo=${GITHUB_REPOSITORY:-imattau/dawkey}
version=${tag#v}
arch=$(uname -m)
artifact="dawkey-$version-linux-$arch.npk"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
gh release download "$tag" --repo "$repo" --dir "$work" \
    --pattern 'dawkey-*.npk' \
    --pattern 'dawkey-*.manifest.json' \
    --pattern SHA256SUMS
(
    cd "$work"
    sha256sum --check --ignore-missing SHA256SUMS
)

npack=$(install_npack "$work")
"$npack" verify "$work/$artifact"
"$npack" verify "$work/dawkey-$version.manifest.json"

relay_args=()
while IFS= read -r relay; do
    [[ -z ${relay//[[:space:]]/} ]] && continue
    relay_args+=(--relay "$relay")
done <<< "$NPACK_RELAYS"
[[ ${#relay_args[@]} -gt 0 ]] || { echo "NPACK_RELAYS has no relay URL" >&2; exit 1; }

server_args=()
while IFS= read -r server; do
    [[ -z ${server//[[:space:]]/} ]] && continue
    server_args+=(--server "$server")
done <<< "${NPACK_BLOSSOM_SERVERS:-}"

# The URL has to serve exactly the bytes the manifest's sha256 names: the
# release job attaches the file before this runs, and npack checks it again.
"$npack" publish "$work/dawkey-$version.manifest.json" \
    --secret-key "$NPACK_SECRET_KEY" \
    "${relay_args[@]}" \
    "${server_args[@]}" \
    --artifact-url "https://github.com/$repo/releases/download/$tag/$artifact" \
    --icon-url "https://raw.githubusercontent.com/$repo/$tag/packaging/dawkey.svg"
