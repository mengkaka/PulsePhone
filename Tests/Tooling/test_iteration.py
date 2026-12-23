"""Host-only build tooling regressions. Never talk to a real device or reserve a build."""
import os
import plistlib
import runpy
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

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
                                              {'run_product_cli': unittest.mock.Mock(side_effect=replies)}):
            self.assertEqual(obj.launch_and_wait_ready(), {'runtimePID': 1})
        unknown = unittest.mock.Mock(side_effect=DEV['DevRebuildLiveError']('unknown'))
        with patch.dict(cls.launch_and_wait_ready.__globals__, {'run_product_cli': unknown}):
            with self.assertRaisesRegex(DEV['DevRebuildLiveError'], 'unknown'):
                obj.launch_and_wait_ready()
            unknown.assert_called_once()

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


if __name__ == '__main__':
    unittest.main()
