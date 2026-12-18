# Releasing Bean

Set `CFBundleVersion` in `BeanInfo.plist` to the three-part GNUstep version
and update the display version alongside it. For example, `0.9.15` gives
the tag `bean-0_9_15` and the source archive `bean-0.9.15.tar.gz`.

After merging the release changes, check out the release commit with a clean
working tree. Use Bash, Git and Python 3 to preview and then push the tag.

```sh
Scripts/release.sh --dry-run
Scripts/release.sh
```

The script pushes only the annotated tag to `origin`. Use `--remote NAME`
on each command to select another remote. A failed push leaves the local tag
available for retry. The script refuses to move an existing tag.

GitHub Actions runs the release tests, builds Bean with Clang and GNUstep,
and runs the Word import and export tests. A matching tag push triggers draft creation. The release job needs permission to write repository
contents with the built-in GitHub token. It attaches a source archive of the
tagged commit and its SHA-256 checksum. Rerunning the job can refresh draft
assets. Published releases are protected from replacement.

If the tag exists but no Actions run started, first ensure the workflow
is on the remote main branch. Pushing the same tag again has no effect.
Use the following command to build and test the existing tag and prepare
its draft without moving it. A manual run without a tag only runs tests.

```sh
gh workflow run ci.yml --ref main -f release_tag=bean-0_9_15
```

Review the draft and generated notes on GitHub. You can publish from a later
commit on the same branch while the version is unchanged. The local tag
must match the GitHub tag. With an authenticated GitHub CLI, run

```sh
Scripts/release.sh --publish --dry-run
Scripts/release.sh --publish
```

Both commands check for a draft with both nonempty assets. The second makes
it public. You can also publish the draft in GitHub's web interface.

Run `python3 Scripts/Tests/test_release.py` to test locally with disposable
Git repositories, a simulated GitHub CLI and `sha256sum`.
