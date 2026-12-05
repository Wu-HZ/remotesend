import base64
import hashlib
import json
import os
import tempfile
from pathlib import Path
import unittest
from unittest.mock import patch
import zipfile

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat
import repair_legacy_windows_update as repair


class LegacyRepairSafetyTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='legacy-repair-test-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.key = Ed25519PrivateKey.generate()
        public = base64.b64encode(self.key.public_key().public_bytes(Encoding.Raw, PublicFormat.Raw)).decode()
        self.trust = patch.object(repair, 'PUBLIC_KEY', public)
        self.trust.start(); self.addCleanup(self.trust.stop)

    def package(self, extra=None):
        package = self.root/'update.zip'
        with zipfile.ZipFile(package, 'w') as archive:
            for name in ['remote_send.exe','flutter_windows.dll','data/app.so','data/flutter_assets/assets/windows_update_helper.ps1']:
                archive.writestr(name, b'fixture')
            if extra: archive.writestr(extra, b'never overwrite user data')
        manifest = dict(schemaVersion=1, appId='remotesend', platform='windows', version='1.2.0.17', url='remote_send.zip',
                        sha256=hashlib.sha256(package.read_bytes()).hexdigest(), size=package.stat().st_size, notes='fixture')
        manifest['signature'] = base64.b64encode(self.key.sign(repair.publisher.signature_message(
            manifest['version'],manifest['sha256'],manifest['size'],manifest['notes']))).decode()
        path=self.root/'manifest.json'; path.write_text(json.dumps(manifest), encoding='utf-8')
        return package,path

    def test_signed_package_is_required(self):
        package,manifest=self.package()
        self.assertEqual(repair.verify_package(package,manifest)['version'],'1.2.0.17')
        data=json.loads(manifest.read_text());data['notes']='modified';manifest.write_text(json.dumps(data))
        with self.assertRaisesRegex(ValueError,'Invalid update signature'):repair.verify_package(package,manifest)

    def test_tampered_package_is_rejected(self):
        package,manifest=self.package();package.write_bytes(b'tampered')
        with self.assertRaisesRegex(ValueError,'SHA-256'):repair.verify_package(package,manifest)

    def test_even_signed_user_config_is_rejected(self):
        for extra in ['config.json','window_state.json','Downloads/personal.txt','../outside.dll']:
            package,manifest=self.package(extra)
            with self.assertRaisesRegex(ValueError,'Unsafe'):repair.verify_package(package,manifest)

    def test_explicit_idle_confirmation_is_required_before_opening_a_process(self):
        package,manifest=self.package()
        with patch.object(repair,'LegacyProcess') as process:
            with self.assertRaisesRegex(ValueError,'Explicit confirmation'):
                repair.repair(package,manifest,self.root,123)
            process.assert_not_called()

    @unittest.skipUnless(os.name == 'nt', 'Windows process handle check')
    def test_a_running_unrelated_process_is_never_accepted(self):
        with self.assertRaisesRegex(ValueError, 'Process image does not match'):
            repair.LegacyProcess(os.getpid(), self.root)

    def test_invalid_pid_is_rejected_before_any_process_is_opened(self):
        with self.assertRaisesRegex(ValueError, 'positive'):
            repair.LegacyProcess(-1, self.root)

    def test_offline_mode_rejects_a_modern_install_before_process_actions(self):
        with patch.object(repair,'file_version',return_value=(1,2,0,16)), patch.object(repair,'assert_install_not_running') as scan:
            with self.assertRaisesRegex(ValueError,'modern updater'):
                repair.OfflineLegacy(self.root)
            scan.assert_not_called()

    def test_offline_response_is_handoff_not_claimed_completion(self):
        package,manifest=self.package()
        install=self.root/'installed';install.mkdir()
        with patch.object(repair,'OfflineLegacy',autospec=True) as identity, patch.object(repair,'ordinary_path'), patch.object(repair,'file_version',return_value=(1,2,0,17)), patch.object(repair,'start_helper',return_value=123):
            identity.return_value.version=(1,2,0,15)
            identity.return_value.pid=456
            result=repair.repair(package,manifest,install,None,confirmed_idle=True,recovery_root=self.root/'recovery')
            self.assertEqual(result['status'],'handoff-ready')
            identity.return_value.assert_identity.assert_called_once()
            identity.return_value.close.assert_called_once()
            self.assertFalse((Path(result['recoveryDirectory'])/'stage/cancel-update').exists())

    def test_v10_recovery_uses_signed_new_helper_not_the_broken_installed_copy(self):
        package,manifest=self.package()
        install=self.root/'actual-install';install.mkdir()
        (install/'remote_send.exe').write_bytes(b'original v10 executable')
        old_helper=install/'data/flutter_assets/assets/windows_update_helper.ps1'
        old_helper.parent.mkdir(parents=True)
        old_helper.write_bytes(b'old helper without UTF-8 BOM')
        private_config=b'{"localUploadApiToken":"synthetic-test-value","portableMode":true}'
        (install/'config.json').write_bytes(private_config)
        def acknowledge(stage,target,release,parent,status):
            self.assertEqual(target,install)
            self.assertEqual((stage/'apply-update.ps1').read_bytes(),b'\xef\xbb\xbf'+b'fixture')
            self.assertEqual((stage/'app/data/flutter_assets/assets/windows_update_helper.ps1').read_bytes(),b'fixture')
            self.assertEqual(old_helper.read_bytes(),b'old helper without UTF-8 BOM')
            return 123
        with patch.object(repair,'OfflineLegacy',autospec=True) as identity, patch.object(repair,'file_version',return_value=(1,2,0,17)), patch.object(repair,'start_helper',side_effect=acknowledge):
            identity.return_value.version=(1,2,0,10)
            identity.return_value.pid=456
            result=repair.repair(package,manifest,install,None,confirmed_idle=True,recovery_root=self.root/'recovery')
        recovery=Path(result['recoveryDirectory'])
        self.assertEqual(result['status'],'handoff-ready')
        self.assertEqual(result['sourceVersion'],'1.2.0.10')
        self.assertEqual((recovery/'original-program/remote_send.exe').read_bytes(),b'original v10 executable')
        self.assertEqual((recovery/'private-user-backup/config.json').read_bytes(),private_config)
        self.assertEqual((install/'config.json').read_bytes(),private_config)

    def test_modern_and_unrelated_versions_are_not_force_closed(self):
        self.assertTrue(repair.legacy_version_allowed((1,2,0,10)))
        self.assertTrue(repair.legacy_version_allowed((1,2,0,15)))
        for version in [(1,2,0,16),(1,2,0,17),(2,0,0,1),(1,1,0,15),(1,2,0,0)]:
            self.assertFalse(repair.legacy_version_allowed(version))


if __name__ == '__main__':unittest.main()
