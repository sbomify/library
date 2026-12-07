#!/usr/bin/env bash
# docker-scan.sh - Resolve a Docker image for SBOM generation
#
# For images that publish no SBOM attestation. This only pins the image to
# its platform digest; the SBOM is generated from the image by the sbomify
# GitHub Action (DOCKER_IMAGE). Prefer the docker source whenever an
# attestation exists, since a scan is a weaker claim than a build-time SBOM.
# shellcheck source-path=SCRIPTDIR
# shellcheck source=../lib/common.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../lib/common.sh
source "${SCRIPT_DIR}/../lib/common.sh"

app="$1"
version=$(get_latest_version "$app")
registry=$(get_config "$app" ".source.registry" "docker.io")
image=$(get_config "$app" ".source.image")
tag=$(get_config "$app" ".source.tag" "$version")
platform="linux/amd64"
image_ref="${registry}/${image}:${tag}"

log_info "Resolving image: $image_ref"

index=$(crane manifest "$image_ref")

IFS='/' read -r plat_os plat_arch <<< "$platform"
image_digest=$(echo "$index" | jq -r --arg os "$plat_os" --arg arch "$plat_arch" '
    .manifests[]? |
    select(.platform.os == $os and .platform.architecture == $arch) |
    select(.annotations["vnd.docker.reference.type"] == null) |
    .digest
' | head -1)

# Single-platform image: the manifest itself is the image
if [[ -z "$image_digest" || "$image_digest" == "null" ]]; then
    image_digest=$(crane digest "$image_ref")
fi

[[ -z "$image_digest" ]] && die "No image found for platform $platform"

log_debug "Image digest: $image_digest"
echo "$image_digest" > image-digest.txt
echo "${registry}/${image}@${image_digest}" > image-ref.txt
