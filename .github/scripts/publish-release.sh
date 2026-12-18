#!/usr/bin/env bash
# Retry draft uploads without replacing assets on a published release.
set -euo pipefail

tag=${1:?Usage: publish-release.sh TAG OUTPUT_DIRECTORY}
output=${2:?Usage: publish-release.sh TAG OUTPUT_DIRECTORY}
version=${tag#bean-}
archive="$output/bean-${version//_/.}.tar.gz"
if is_draft=$(gh release view "$tag" --json isDraft --jq '.isDraft'); then
    if [ "$is_draft" != true ]; then
        echo "Release $tag is already published; refusing to replace assets" >&2
        exit 1
    fi
    gh release upload "$tag" "$archive" "$archive.sha256" --clobber
else
    gh release create "$tag" "$archive" "$archive.sha256" \
        --verify-tag --draft --title "Bean ${version//_/.}" \
        --generate-notes
fi
