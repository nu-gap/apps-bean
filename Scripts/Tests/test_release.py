"""Exercise release tags in disposable repos and publishing with a fake gh."""

import json
import os
import plistlib
import tarfile
import shutil
from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
TAG = 'bean-0_6_0'


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.repo = self.root / 'repo'
        self.repo.mkdir()
        self.output = self.root / 'release assets'
        self.git('init', '-q')
        self.git('config', 'user.name', 'Release Test')
        self.git('config', 'user.email', 'test@example.invalid')
        self.write_version('0.6.0')
        scripts = self.repo / 'Scripts'
        scripts.mkdir()
        for name in ('release.sh', 'release-version.py'):
            shutil.copy2(ROOT / 'Scripts' / name, scripts)
        (self.repo / 'source.txt').write_text('committed source\n')
        self.git('add', '.')
        self.git('commit', '-qm', 'Fixture')
        self.git('tag', '-a', TAG, '-m', 'Release')

    def git(self, *args):
        return subprocess.check_output(['git', *args], cwd=self.repo)

    def write_version(self, version):
        (self.repo / 'BeanInfo.plist').write_bytes(
            plistlib.dumps({'CFBundleVersion': version}))

    def package(self, tag=TAG):
        return subprocess.run(
            [ROOT / '.github/scripts/package-release.sh', tag, self.output],
            cwd=self.repo, capture_output=True, text=True)

    def test_archive_uses_tagged_sources_and_checksum(self):
        (self.repo / 'source.txt').write_text('local edits')
        self.write_version('0.7.0')
        result = self.package()
        self.assertEqual(result.returncode, 0, result.stderr)
        archive = self.output / 'bean-0.6.0.tar.gz'
        subprocess.run(['sha256sum', '-c', archive.name + '.sha256'],
                       cwd=self.output, check=True)
        with tarfile.open(archive) as bundle:
            self.assertEqual(bundle.extractfile('bean-0.6.0/source.txt').read(),
                             b'committed source\n')

    def test_rejects_wrong_version_and_wrong_commit(self):
        self.git('tag', 'bean-0_6_1')
        self.assertNotEqual(self.package('bean-0_6_1').returncode, 0)
        self.git('commit', '--allow-empty', '-qm', 'New commit')
        self.assertNotEqual(self.package().returncode, 0)
        self.assertFalse(self.output.exists())

    def prepare(self):
        self.git('tag', '-d', TAG)
        self.git('commit', '--allow-empty', '-qm', 'Release command')
        self.remote = self.root / 'remote.git'
        subprocess.run(['git', 'init', '--bare', '-q', str(self.remote)], check=True)
        self.git('remote', 'add', 'origin', str(self.remote))

    def run_release(self, *args, env=None):
        # Invoke outside the checkout to verify script-relative path handling.
        return subprocess.run(
            [str(self.repo / 'Scripts/release.sh'), *args], cwd=self.root,
            env=env, capture_output=True, text=True)

    def test_pushes_only_annotated_version_tag_and_can_retry(self):
        self.prepare()
        for attempt in range(2):
            result = self.run_release()
            self.assertEqual(result.returncode, 0, result.stderr)
        refs = subprocess.check_output(
            ['git', '--git-dir=' + str(self.remote), 'for-each-ref',
             '--format=%(refname)']).decode().splitlines()
        self.assertEqual(refs, ['refs/tags/' + TAG])
        self.assertEqual(self.git('cat-file', '-t', TAG).strip(), b'tag')
        self.assertEqual(self.git('rev-parse', TAG + '^{commit}'),
                         self.git('rev-parse', 'HEAD'))

    def test_dry_run_creates_no_tag(self):
        self.prepare()
        result = self.run_release('--dry-run')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('Would tag commit', result.stdout)
        self.assertEqual(self.git('tag', '--list'), b'')

    def test_dirty_tree_is_rejected(self):
        self.prepare()
        (self.repo / 'untracked').write_text('unfinished work')
        result = self.run_release()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('Commit or stash', result.stderr)
        self.assertEqual(self.git('tag', '--list'), b'')

    def test_conflicting_local_tag_is_rejected(self):
        self.prepare()
        self.git('tag', TAG, 'HEAD^')
        result = self.run_release()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('refusing to move', result.stderr)
        self.assertEqual(self.git('rev-parse', TAG), self.git('rev-parse', 'HEAD^'))

    def test_conflicting_remote_tag_is_not_replaced(self):
        self.prepare()
        self.git('tag', TAG, 'HEAD^')
        self.git('push', '-q', 'origin', 'refs/tags/' + TAG)
        old = self.git('rev-parse', TAG)
        self.git('tag', '-d', TAG)
        result = self.run_release()
        self.assertNotEqual(result.returncode, 0)
        actual = subprocess.check_output(
            ['git', '--git-dir=' + str(self.remote), 'rev-parse', TAG])
        self.assertEqual(actual, old)

    def test_custom_remote(self):
        self.prepare()
        self.git('remote', 'rename', 'origin', 'release-target')
        result = self.run_release('--remote', 'release-target')
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_invalid_arguments_and_missing_remote(self):
        self.prepare()
        for args in (('--bad',), ('--remote',), ('--remote', 'missing')):
            with self.subTest(args=args):
                self.assertNotEqual(self.run_release(*args).returncode, 0)
                self.assertEqual(self.git('tag', '--list'), b'')

    def test_invalid_version_is_rejected(self):
        self.prepare()
        self.write_version('bad')
        self.git('commit', '-qam', 'Invalid version')
        result = self.run_release()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('Missing or invalid', result.stderr)
        self.assertEqual(self.git('tag', '--list'), b'')

    def test_version_bump_only_needs_version_file(self):
        self.prepare()
        self.write_version('0.7.0')
        self.git('commit', '-qam', 'Bump version')
        result = self.run_release('--dry-run')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('bean-0_7_0', result.stdout)
        self.assertEqual(self.git('tag', '--list'), b'')

    def fake_gh(self, ready):
        fake = self.root / 'gh'
        fake.write_text('''#!/usr/bin/env python3
import json, os, sys
if sys.argv[1] == 'api':
    print(os.environ['REMOTE_TAG'])
    sys.exit(0)
with open(os.environ['GH_CALLS'], 'a') as log:
    log.write(json.dumps(sys.argv[1:]) + '\\n')
if sys.argv[2] == 'view':
    if os.environ['DRAFT_READY'] == 'missing':
        sys.exit(1)
    print(os.environ['DRAFT_READY'])
''')
        fake.chmod(0o755)
        log = self.root / 'gh-calls'
        return {
            **os.environ, 'PATH': str(self.root) + os.pathsep + os.environ['PATH'],
            'GH_CALLS': str(log), 'DRAFT_READY': ready}

    def gh_calls(self):
        log = self.root / 'gh-calls'
        return [json.loads(line) for line in log.read_text().splitlines()]

    def run_draft(self, state):
        self.package().check_returncode()
        return subprocess.run(
            [ROOT / '.github/scripts/publish-release.sh', TAG, self.output],
            cwd=self.repo, env=self.fake_gh(state), capture_output=True, text=True)

    def test_creates_draft_with_verified_tag(self):
        self.run_draft('missing').check_returncode()
        create = self.gh_calls()[1]
        self.assertEqual(create[:3], ['release', 'create', TAG])
        self.assertIn('--draft', create)
        self.assertIn('--verify-tag', create)
        self.assertIn(str(self.output / 'bean-0.6.0.tar.gz'), create)
        self.assertIn(str(self.output / 'bean-0.6.0.tar.gz.sha256'), create)

    def test_retries_draft_upload(self):
        self.run_draft('true').check_returncode()
        upload = self.gh_calls()[1]
        self.assertEqual(upload[:3], ['release', 'upload', TAG])
        self.assertIn('--clobber', upload)

    def test_never_replaces_published_assets(self):
        self.assertNotEqual(self.run_draft('false').returncode, 0)
        self.assertEqual(len(self.gh_calls()), 1)

    def fake_publish(self, ready, *args, mismatch=False):
        self.prepare()
        self.git('tag', TAG)
        self.git('remote', 'set-url', 'origin', 'git@github.com:nu-gap/apps-bean.git')
        self.git('commit', '--allow-empty', '-qm', 'Workflow fix after tagging')
        env = self.fake_gh(ready)
        env['REMOTE_TAG'] = self.git('rev-parse', 'HEAD' if mismatch else TAG).decode().strip()
        result = self.run_release('--publish', *args, env=env)
        if mismatch:
            self.assertFalse((self.root / 'gh-calls').exists())
            return result, []
        return result, self.gh_calls()

    def test_refuses_mismatched_remote_tag(self):
        result, _ = self.fake_publish('true', mismatch=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('tags differ', result.stderr)

    def test_missing_draft_explains_recovery_without_publishing(self):
        result, calls = self.fake_publish('missing')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('https://github.com/nu-gap/apps-bean/actions', result.stderr)
        self.assertIn('release_tag=' + TAG, result.stderr)
        self.assertEqual(len(calls), 1)

    def test_publish_completed_draft(self):
        result, calls = self.fake_publish('true')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(calls[1], ['release', 'edit', TAG, '--repo',
                                  'github.com/nu-gap/apps-bean', '--draft=false'])
        self.assertIn('bean-0.6.0.tar.gz.sha256', calls[0][-1])

    def test_publish_dry_run_does_not_edit(self):
        result, calls = self.fake_publish('true', '--dry-run')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('Would publish', result.stdout)
        self.assertEqual(len(calls), 1)

    def test_incomplete_or_published_release_is_rejected(self):
        result, calls = self.fake_publish('false')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('completed source assets', result.stderr)
        self.assertEqual(len(calls), 1)


if __name__ == '__main__':
    unittest.main()
