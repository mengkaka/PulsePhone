"""Host-only build tooling regressions. Never talk to a real device or reserve a build."""
import os
import plistlib
import runpy
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

ROOT = Path(__file__).resolve().parents[2]
DEV = runpy.run_path(str(ROOT / 'Scripts/dev-rebuild-live'))
PACKAGE = DEV['PACKAGE']


class DevBuildTests(unittest.TestCase):
    def test_reuse_requires_seal_and_identity_and_exact_component(self):
        inputs = {'bundle': 'raw', 'helpers': {'a': 'a1', 'b': 'b1'}}
        receipt = {'sealed': 'current', 'identity': '-', 'inputs': inputs}
        plan = DEV['reuse_plan']
        self.assertEqual(plan(receipt, 'current', inputs, '-'), (True, {'a', 'b'}))
        self.assertEqual(plan(receipt, 'modified', inputs, '-'), (False, set()))
        self.assertEqual(plan(receipt, 'current', inputs, 'new'), (False, set()))
        changed = {'bundle': 'other', 'helpers': {'a': 'a1', 'b': 'b2'}}
        self.assertEqual(plan(receipt, 'current', changed, '-'), (False, {'a'}))

    def test_only_readiness_rejection_allows_live_retry(self):
        cls = DEV['LiveRebuildOrchestrator']
        obj = cls.__new__(cls)
        obj.canonical_udid, obj.ready_timeout_seconds = 'TEST', 5
        obj.ready_projection = lambda: {'runtimePID': 1}
        replies = [DEV['CapabilityPreparing']('preparing'), {'result': {'disposition': 'opened'}},
                   {'result': {'targets': [{'state': 'full'}]}}]
        with patch.dict(cls.launch_and_wait_ready.__globals__, {'log_event': lambda *a, **kw: None}),              patch('time.sleep'), patch.dict(cls.launch_and_wait_ready.__globals__,
                                              {'run_product_cli': Mock(side_effect=replies)}):
            self.assertEqual(obj.launch_and_wait_ready(), {'runtimePID': 1})
        unknown = Mock(side_effect=DEV['DevRebuildLiveError']('unknown'))
        with patch.dict(cls.launch_and_wait_ready.__globals__, {'run_product_cli': unknown}):
            with self.assertRaisesRegex(DEV['DevRebuildLiveError'], 'unknown'):
                obj.launch_and_wait_ready()
            unknown.assert_called_once()

    def test_snapshot_preserves_staging_identity_across_locales(self):
        with tempfile.TemporaryDirectory(prefix='中文 路径 ') as directory:
            staging = Path(directory)
            # Give a harmless process a staging argv[0] so real ps must preserve it.
            command = str(staging / 'PulsePhone.app/Contents/Helpers/PulsePhoneRuntime')
            with subprocess.Popen([command, '30'], executable='/bin/sleep') as child:
                try:
                    identities = []
                    for locale in ('zh_CN.UTF-8', 'en_US.UTF-8', 'C'):
                        with self.subTest(locale=locale), patch.dict(os.environ, LC_ALL=locale):
                            snapshot = DEV['process_snapshot']()
                            owned = PACKAGE['staging_owned_processes'](snapshot, staging)
                            self.assertEqual([proc.pid for proc in owned], [child.pid])
                            self.assertEqual(owned[0].command, command + ' 30')
                            identities.append(DEV['process_key'](owned[0]))
                            with self.assertRaisesRegex(PACKAGE['PackagingError'], 'active staging'):
                                PACKAGE['require_staging_inactive'](staging)
                            self.assertEqual(os.environ['LC_ALL'], locale)
                    self.assertEqual(len(set(identities)), 1)
                finally:
                    child.terminate()

    def test_snapshot_still_rejects_truncated_rows(self):
        with patch('subprocess.check_output', return_value='101 1 101 501 Mon Jul 27 10:23:52 2026\n'):
            with self.assertRaisesRegex(PACKAGE['PackagingError'], 'invalid process snapshot row'):
                DEV['process_snapshot']()

    def test_dev_cannot_take_over_another_runtime(self):
        proc = PACKAGE['ProcessIdentity'](99, 1, 99, os.geteuid(), 'now',
            '/Applications/PulsePhone.app/Contents/Helpers/PulsePhoneRuntime --canonical-udid TEST')
        with self.assertRaisesRegex(DEV['DevRebuildLiveError'], 'different Runtime'):
            DEV['scoped_staging_processes']('TEST', [proc])

    def test_dev_cannot_replace_a_bundle_with_a_live_process(self):
        with tempfile.TemporaryDirectory() as directory:
            staging = Path(directory)
            command = str(staging / 'PulsePhone.app/Contents/MacOS/PulsePhone') + ' --gui-host'
            proc = PACKAGE['ProcessIdentity'](98, 1, 98, os.geteuid(), 'now', command)
            with patch.dict(PACKAGE['staging_owned_processes'].__globals__, {'process_snapshot': lambda: [proc]}):
                with self.assertRaisesRegex(PACKAGE['PackagingError'], 'active staging'):
                    PACKAGE['publish_staging'](staging / 'missing', staging)

    def test_local_build_is_not_releasable(self):
        release = runpy.run_path(str(ROOT / 'Scripts/release-app'))
        validate = release['validate_staging_app']
        with tempfile.TemporaryDirectory() as directory:
            app = Path(directory) / 'PulsePhone.app'
            (app / 'Contents').mkdir(parents=True)
            with patch.dict(validate.__globals__, {'STAGING_APP': app}):
                for kind in ['dev', 'test']:
                    (app / 'Contents/Info.plist').write_bytes(plistlib.dumps({'PulsePhoneLocalBuild': kind}))
                    with self.assertRaisesRegex(release['ReleaseError'], 'local builds'):
                        validate()


class TestAssemblyTests(unittest.TestCase):
    def setUp(self):
        self.test = runpy.run_path(str(ROOT / 'Scripts/test-package'))
        self.package = self.test['PACKAGE']
        (ROOT / 'build').mkdir(exist_ok=True)
        self.tmp = tempfile.TemporaryDirectory(dir=ROOT / 'build')
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.app = self.root / 'PulsePhone.app'
        (self.app / 'Contents').mkdir(parents=True)
        config = self.package['load_canonical'](self.package['CONFIGURATION_PATH'])
        config['infoPlist']['PulsePhoneLocalBuild'] = 'test'
        (self.app / 'Contents/Info.plist').write_bytes(plistlib.dumps(config['infoPlist']))
        manifest = self.package['content_manifest'](self.app)
        digest = self.package['domain_hash'](self.package['APP_CONTENT_DOMAIN'], manifest)
        self.candidate = {'candidateKind': 'developmentAssembly', 'sourceCommit': 'a' * 40,
                          'worktreeState': 'clean', 'appBundleContentManifest': manifest,
                          'candidate': {'appVersion': config['appVersion'], 'buildID': config['buildID'],
                                        'appBundleContentHash': digest}}
        objects = self.root / self.test['OBJECTS']
        objects.mkdir(parents=True)
        path = self.package['write_candidate'](objects, self.candidate)
        self.receipt = {'identity': '-', 'path': str(path.relative_to(self.root)),
                        'releaseCandidateInputHash': self.package['domain_hash'](
                            self.package['CANDIDATE_INPUT_DOMAIN'], self.candidate)}
        self.verify = self.test['verify']
        self.enter_patch(patch.dict(self.verify.__globals__, {'ROOT': self.root}))
        self.enter_patch(patch.dict(self.package, repository_state=lambda: ('a' * 40, 'clean'),
                                    development_signing_identity=lambda _: '-', verify_seal=Mock()))

    def enter_patch(self, context):
        context.start()
        self.addCleanup(context.stop)

    def test_reject_stale_identity_and_changed_tree(self):
        self.verify(self.receipt, self.app)
        for key in ['path', 'identity', 'releaseCandidateInputHash']:
            with self.assertRaises(self.package['PackagingError']):
                self.verify({**self.receipt, key: 'wrong'}, self.app)
        with patch.dict(self.package, repository_state=lambda: ('b' * 40, 'clean')):
            with self.assertRaisesRegex(self.package['PackagingError'], 'source mismatch'):
                self.verify(self.receipt, self.app)
        (self.app / 'unexpected').touch()
        with self.assertRaisesRegex(self.package['PackagingError'], 'content mismatch'):
            self.verify(self.receipt, self.app)

    def test_test_assembly_never_reserves_or_publishes_even_on_build_failure(self):
        build = self.package['package_app']
        with patch.dict(build.__globals__, BUILD=self.root, repository_state=lambda: ('a' * 40, 'clean'),
                        allocated_build_configuration=Mock(side_effect=AssertionError('number reserved')),
                        publish_staging=Mock(side_effect=AssertionError('staging replaced')),
                        swift_products=Mock(side_effect=RuntimeError('build failed'))):
            with self.assertRaisesRegex(RuntimeError, 'build failed'):
                build('build/evidence/objects', None, publish_staging_app=False, test_directory=self.root)
            with self.assertRaisesRegex(self.package['PackagingError'], 'must not publish'):
                build('build/evidence/objects', None, test_directory=self.root)
            self.assertFalse(list(self.root.glob('cold-*')))


if __name__ == '__main__':
    unittest.main()
