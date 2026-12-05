"""A Windows delivery must be a complete app, not an update-only subset."""
from pathlib import Path
import struct
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import patch
import zipfile

import package_windows_release as pack


def pe(machine=0x8664):
    header=bytearray(64);header[:2]=b'MZ';struct.pack_into('<I',header,60,64)
    return bytes(header)+b'PE\0\0'+struct.pack('<H',machine)


class CompletePortableReleaseTest(unittest.TestCase):
    def setUp(self):
        self.temp=TemporaryDirectory();self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name);self.bundle=self.root/'Release';self.bundle.mkdir()
        self.output=self.root/'RemoteSend-Windows.zip'
        for name in pack.REQUIRED_PROGRAM_FILES|{'window_manager_plugin.dll','data/flutter_assets/icon.png'}:
            path=self.bundle/name;path.parent.mkdir(parents=True,exist_ok=True)
            path.write_bytes(pe() if name.endswith(('.exe','.dll')) else b'release fixture')
        self.version=patch.object(pack.subprocess,'run',return_value=SimpleNamespace(returncode=0))
        self.version.start();self.addCleanup(self.version.stop)

    def build(self):return pack.package_release(self.bundle,self.output,'1.2.0.18')

    def test_one_zip_contains_all_program_and_runtime_files_but_no_user_data(self):
        for name in ['config.json','window_state.json','Downloads/private.txt','logs/private.log','RemoteSendUpdateRepair.exe']:
            path=self.bundle/name;path.parent.mkdir(parents=True,exist_ok=True);path.write_text('private')
        report=self.build()
        with zipfile.ZipFile(self.output) as archive:
            names=set(archive.namelist())
            self.assertTrue(pack.REQUIRED_PROGRAM_FILES<=names)
            self.assertIn('window_manager_plugin.dll',names)
            self.assertFalse(any(n.startswith(('Downloads/','logs/')) or n in ['config.json','window_state.json','RemoteSendUpdateRepair.exe'] for n in names))
        self.assertTrue(report['completePortableApp'])

    def test_runtime_or_flutter_asset_omission_is_rejected(self):
        for name in ['msvcp140.dll','data/icudtl.dat','data/flutter_assets/assets/windows_update_helper.ps1']:
            path=self.bundle/name;data=path.read_bytes();path.unlink()
            with self.assertRaisesRegex(ValueError,'Incomplete portable app'):self.build()
            path.write_bytes(data)

    def test_mixed_architecture_runtime_is_rejected(self):
        (self.bundle/'vcruntime140.dll').write_bytes(pe(0x14c))
        with self.assertRaisesRegex(ValueError,'Windows x64'):self.build()

    def test_test_aot_is_not_a_delivery(self):
        (self.bundle/'data/app.so').write_bytes(b'Isolated Windows update integration')
        with self.assertRaisesRegex(ValueError,'test AOT'):self.build()

    def test_wrong_exe_version_is_rejected(self):
        with patch.object(pack.subprocess,'run',return_value=SimpleNamespace(returncode=1)):
            with self.assertRaisesRegex(ValueError,'EXE version'):self.build()

    def test_no_overwrite_and_no_output_inside_bundle(self):
        self.output.write_text('existing')
        with self.assertRaisesRegex(ValueError,'overwrite'):self.build()
        self.assertEqual(self.output.read_text(),'existing')
        with self.assertRaisesRegex(ValueError,'outside'):
            pack.package_release(self.bundle,self.bundle/'new.zip','1.2.0.18')

    def test_invalid_version_is_rejected(self):
        with self.assertRaisesRegex(ValueError,'four-segment'):
            pack.package_release(self.bundle,self.output,'newest')


if __name__=='__main__':unittest.main()
