"""Do not ship a 16 KiB ZIP that still embeds a 4 KiB-only ELF."""
from pathlib import Path
import struct
from tempfile import TemporaryDirectory
import unittest
import zipfile

from create_android_update import verify_native_alignment
from build_android_release import android_environment,rejected_compiler_diagnostic


def elf64(alignment=16384,vaddr=0):
    header=bytearray(64)
    header[:6]=b'\x7fELF\x02\x01'
    struct.pack_into('<H',header,18,183)
    struct.pack_into('<Q',header,32,64)
    struct.pack_into('<HH',header,54,56,1)
    return bytes(header)+struct.pack('<IIQQQQQQ',1,5,0,vaddr,0,120,120,alignment)


class AndroidNativeAlignmentTest(unittest.TestCase):
    def setUp(self):
        self.temp=TemporaryDirectory();self.addCleanup(self.temp.cleanup)
        self.apk=Path(self.temp.name)/'fixture.apk'

    def archive(self,data,stored=False,aligned=False):
        info=zipfile.ZipInfo('lib/arm64-v8a/libapp.so')
        info.compress_type=zipfile.ZIP_STORED if stored else zipfile.ZIP_DEFLATED
        if aligned:
            padding=(16384-30-len(info.filename.encode()))%16384
            info.extra=struct.pack('<HH',0xcafe,padding-4)+bytes(padding-4)
        with zipfile.ZipFile(self.apk,'w') as archive:archive.writestr(info,data)

    def test_compressed_16k_elf_passes(self):
        self.archive(elf64());self.assertEqual(len(verify_native_alignment(self.apk)),1)

    def test_4k_elf_is_rejected_even_when_the_zip_entry_is_16k_aligned(self):
        self.archive(elf64(4096),stored=True,aligned=True)
        with self.assertRaisesRegex(ValueError,'ELF lacks 16 KiB'):verify_native_alignment(self.apk)

    def test_uncompressed_native_library_requires_zip_alignment(self):
        self.archive(elf64(),stored=True)
        with self.assertRaisesRegex(ValueError,'ZIP aligned'):verify_native_alignment(self.apk)
        self.archive(elf64(),stored=True,aligned=True);self.assertEqual(len(verify_native_alignment(self.apk)),1)

    def test_invalid_elf_and_incongruent_segments_are_rejected(self):
        for data in [b'not an ELF',elf64(vaddr=1)]:
            self.archive(data)
            with self.assertRaises(ValueError):verify_native_alignment(self.apk)

    def test_missing_arm64_libraries_are_rejected(self):
        with zipfile.ZipFile(self.apk,'w') as archive:archive.writestr('asset.txt',b'fixture')
        with self.assertRaisesRegex(ValueError,'no arm64'):verify_native_alignment(self.apk)

    def test_build_flags_are_child_process_only_and_preserve_existing_flags(self):
        original={'CARGO_ENCODED_RUSTFLAGS':'-C\x1fopt-level=z'}
        result=android_environment(original)
        self.assertEqual(original,{'CARGO_ENCODED_RUSTFLAGS':'-C\x1fopt-level=z'})
        self.assertIn('link-arg=-Wl,-z,max-page-size=16384',result['CARGO_ENCODED_RUSTFLAGS'].split('\x1f'))
        self.assertTrue(result['CARGO_ENCODED_RUSTFLAGS'].startswith(original['CARGO_ENCODED_RUSTFLAGS']))

    def test_kotlin_metadata_error_is_not_hidden_by_zero_gradle_exit(self):
        self.assertTrue(rejected_compiler_diagnostic('e: Module was compiled with an incompatible version of Kotlin.'))
        self.assertFalse(rejected_compiler_diagnostic('BUILD SUCCESSFUL; deprecated API warning'))

    def test_ambiguous_plain_rustflags_are_not_silently_dropped(self):
        with self.assertRaisesRegex(ValueError,'CARGO_ENCODED_RUSTFLAGS'):
            android_environment({'RUSTFLAGS':'-C opt-level=z'})


if __name__=='__main__':unittest.main()
