"""Publisher must never sign the real-runner shutdown test as an app update."""
import tempfile
from pathlib import Path
from types import SimpleNamespace
import unittest
from unittest.mock import patch
import zipfile

import create_windows_update as publisher


class ShutdownProbePublishingTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='windows-publisher-test-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.key = self.root / 'unused-key'
        self.key.write_text('not a signing key; tests stop before signing', encoding='utf-8')

    def archive(self, app_code: bytes) -> Path:
        package = self.root / 'test.zip'
        with zipfile.ZipFile(package, 'w') as archive:
            for name in publisher.REQUIRED_PROGRAM_FILES:
                archive.writestr(name, app_code if name=='data/app.so' else b'fixture')
        return package

    def test_probe_is_rejected_before_pe_validation_or_signing(self):
        package = self.archive(b'AOT fixture: Isolated Windows shutdown test')
        with patch.object(publisher.subprocess, 'run') as process:
            with self.assertRaisesRegex(ValueError, 'probe AOT'):
                publisher.create_manifest(package, '1.2.0.16', '', self.key)
            process.assert_not_called()

    def test_full_app_integration_driver_is_never_signed_for_production(self):
        package = self.archive(b'AOT fixture: Isolated Windows update integration')
        with self.assertRaisesRegex(ValueError, 'probe AOT'):
            publisher.create_manifest(package, '1.2.0.17', '', self.key)

    def test_nonprobe_keeps_the_existing_exe_version_gate(self):
        package = self.archive(b'ordinary app fixture')
        with patch.object(publisher.subprocess, 'run', return_value=SimpleNamespace(returncode=1)) as process:
            with self.assertRaisesRegex(ValueError, 'FileVersion'):
                publisher.create_manifest(package, '1.2.0.16', '', self.key)
            process.assert_called_once()

    def test_update_only_archive_missing_runtime_is_not_publishable(self):
        package=self.archive(b'ordinary app fixture')
        incomplete=self.root/'partial.zip'
        with zipfile.ZipFile(package) as source, zipfile.ZipFile(incomplete,'w') as target:
            for name in source.namelist():
                if name!='vcruntime140.dll':target.writestr(name,source.read(name))
        with self.assertRaisesRegex(ValueError,'incomplete Windows portable ZIP'):
            publisher.create_manifest(incomplete,'1.2.0.18','',self.key)

    def test_probe_executable_name_cannot_enter_the_program_allowlist(self):
        self.assertFalse(publisher.allowed_program_path('remote_send_exit_probe.exe'))


if __name__ == '__main__':
    unittest.main()
