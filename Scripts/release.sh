#!/usr/bin/env bash
# Start a CI source release, or publish its completed draft.
set -euo pipefail

usage() {
    cat <<'EOF'
Usage: Scripts/release.sh [--dry-run] [--remote NAME] [--publish]

Read the release number from BeanInfo.plist, create an annotated bean-X_Y_Z tag
at HEAD, and push that tag to origin to start CI. The working tree must
be clean. Existing tags at HEAD may be reused after a failed push.

  --remote NAME  Push to this Git remote (default: origin).
  --dry-run      Validate and print the intended action without changes.
  --publish      Publish the completed GitHub draft instead of pushing a tag.
                 Run after CI finishes and you have reviewed the draft.
                 Requires an authenticated GitHub CLI (gh).
  -h, --help     Show this help.
EOF
}

remote=origin
dry_run=false
publish=false
while [ "$#" -gt 0 ]; do
    case "$1" in
        --remote)
            if [ "$#" -lt 2 ] || [[ "$2" == -* ]] || [ -z "$2" ]; then
                echo '--remote requires a remote name' >&2
                exit 1
            fi
            remote=$2
            shift 2
            ;;
        --dry-run) dry_run=true; shift ;;
        --publish) publish=true; shift ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; exit 1 ;;
    esac
done

cd "$(dirname "${BASH_SOURCE[0]}")/.."
if [ -n "$(git status --porcelain --untracked-files=normal)" ]; then
    echo 'Commit or stash working-tree changes before releasing.' >&2
    exit 1
fi
version=$(python3 Scripts/release-version.py)
tag="bean-${version//./_}"
head=$(git rev-parse HEAD)
url=$(git remote get-url --push "$remote")
if git show-ref --verify --quiet "refs/tags/$tag"; then
    if [ "$publish" = false ] && [ "$(git rev-parse "refs/tags/$tag^{commit}")" != "$head" ]; then
        echo "Existing tag $tag does not identify HEAD; refusing to move it." >&2
        exit 1
    fi
    tag_exists=true
else
    tag_exists=false
fi

if [ "$publish" = true ]; then
    if [ "$tag_exists" != true ]; then
        echo "Fetch the release tag $tag before publishing." >&2
        exit 1
    fi
    # gh --repo accepts HOST/OWNER/REPO; normalize common Git remote URLs.
    case "$url" in
        https://*) repository=${url#https://} ;;
        git@*:*) repository=${url#git@}; repository=${repository/:/\/} ;;
        *) echo "Unsupported GitHub remote URL: $url" >&2; exit 1 ;;
    esac
    repository=${repository%.git}
    # main may have advanced while CI prepared the tagged source.
    if ! git merge-base --is-ancestor "refs/tags/$tag^{commit}" "$head"; then
        echo "Release tag $tag is outside the current branch history." >&2
        exit 1
    fi
    remote_tag=$(gh api --hostname "${repository%%/*}" \
        "repos/${repository#*/}/git/ref/tags/$tag" --jq .object.sha)
    if [ "$remote_tag" != "$(git rev-parse "refs/tags/$tag")" ]; then
        echo "Local and GitHub tags differ for $tag. Refusing to publish." >&2
        exit 1
    fi
    archive="bean-$version.tar.gz"
    # A draft may exist while CI is uploading: require both nonempty assets.
    if ! ready=$(gh release view "$tag" --repo "$repository" --json isDraft,assets \
        --jq ".isDraft and (any(.assets[]; .name == \"$archive\" and .size > 0)) and (any(.assets[]; .name == \"$archive.sha256\" and .size > 0))"); then
        echo "Cannot read the GitHub release for $tag. A pushed tag alone is insufficient." >&2
        echo "Check https://$repository/actions for a pending or failed build." >&2
        echo "If no run exists, ensure ci.yml is on main, then run:" >&2
        echo "  gh workflow run ci.yml --repo $repository --ref main -f release_tag=$tag" >&2
        echo "If the draft exists, check gh authentication and repository access." >&2
        exit 1
    fi
    if [ "$ready" != true ]; then
        echo "Release $tag must be a draft with both completed source assets." >&2
        exit 1
    fi
    if [ "$dry_run" = true ]; then
        echo "Would publish draft $tag in $repository."
    else
        gh release edit "$tag" --repo "$repository" --draft=false
    fi
    exit 0
fi

if [ "$dry_run" = true ]; then
    echo "Would tag commit $head as $tag and push it to $remote ($url)."
    exit 0
fi
if [ "$tag_exists" = false ]; then
    git tag -a "$tag" "$head" -m "Bean $version"
fi
# Push only this tag; never force-update an existing remote tag.
git push --no-follow-tags "$remote" "refs/tags/$tag:refs/tags/$tag"
echo "Pushed $tag. CI will prepare a draft after the build and tests pass."
echo 'Review the completed draft, then run Scripts/release.sh --publish with the same --remote.'
