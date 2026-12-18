#!/usr/bin/env bash
set -euo pipefail

tag=${1:?Usage: package-release.sh TAG OUTPUT_DIRECTORY}
output=${2:?Usage: package-release.sh TAG OUTPUT_DIRECTORY}
version=$(python3 Scripts/release-version.py)
if [[ "$tag" != "bean-${version//./_}" ]]; then
    echo "Expected bean-${version//./_} for BeanInfo.plist version $version" >&2
    exit 1
fi
if [[ "$(git rev-parse "refs/tags/$tag^{commit}")" != "$(git rev-parse HEAD)" ]]; then
    echo "Release tag must identify the checked-out commit" >&2
    exit 1
fi

mkdir -p "$output"
archive="bean-$version.tar.gz"
git archive --format=tar --prefix="bean-$version/" HEAD | gzip -n > "$output/$archive"
(cd "$output" && sha256sum "$archive" > "$archive.sha256")
