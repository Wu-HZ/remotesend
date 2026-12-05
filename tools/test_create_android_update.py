"""Release signing must preserve Android package/version/certificate identity."""
import base64
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import patch
import zipfile

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives.serialization import Encoding,PrivateFormat,PublicFormat,NoEncryption
import create_android_update as publisher
from test_android_native_alignment import elf64


class AndroidPublishingTest(unittest.TestCase):
    def setUp(self):
        self.temp=TemporaryDirectory();self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name);self.apk=self.root/'candidate.apk';self.old=self.root/'previous.apk'
        with zipfile.ZipFile(self.apk,'w',zipfile.ZIP_DEFLATED) as archive:archive.writestr('lib/arm64-v8a/libapp.so',elf64())
        self.old.write_bytes(b'previous fixture')
        self.key=Ed25519PrivateKey.generate();self.key_file=self.root/'test-only.pem'
        self.key_file.write_bytes(self.key.private_bytes(Encoding.PEM,PrivateFormat.PKCS8,NoEncryption()))
        self.pub=patch.object(publisher,'EXPECTED_PUBLIC_KEY',base64.b64encode(self.key.public_key().public_bytes(Encoding.Raw,PublicFormat.Raw)).decode())
        self.pub.start();self.addCleanup(self.pub.stop)
        self.cert='a'*64

    def metadata(self,path,**_):return (publisher.PACKAGE_NAME,15 if path==self.old else 20,'1.2.0',self.cert)

    def create(self):return publisher.create_manifest(self.apk,'1.2.0.20','candidate',self.key_file,self.old)

    def test_matching_previous_cert_and_incremented_version_are_signed(self):
        with patch.object(publisher,'apk_metadata',side_effect=self.metadata):result=self.create()
        self.assertEqual(result['platform'],'android');self.assertEqual(result['versionCode'],20)
        self.assertEqual(result['url'],'remote_send.apk')
        self.key.public_key().verify(base64.b64decode(result['signature']),publisher.signature_message(result['version'],20,result['sha256'],result['size'],result['notes']))

    def test_wrong_package_name_or_version_is_rejected(self):
        for current in [('other.app',20,'1.2.0',self.cert),(publisher.PACKAGE_NAME,19,'1.2.0',self.cert),(publisher.PACKAGE_NAME,20,'2.0.0',self.cert)]:
            with patch.object(publisher,'apk_metadata',return_value=current):
                with self.assertRaisesRegex(ValueError,'identity or version'):self.create()

    def test_certificate_change_downgrade_and_wrong_previous_package_are_rejected(self):
        for previous in [(publisher.PACKAGE_NAME,15,'1.2.0','b'*64),(publisher.PACKAGE_NAME,20,'1.2.0',self.cert),('other.app',15,'1.2.0',self.cert)]:
            with patch.object(publisher,'apk_metadata',side_effect=lambda p,**_: previous if p==self.old else self.metadata(p)):
                with self.assertRaisesRegex(ValueError,'compatible update'):self.create()

    def test_release_limits_fail_before_signing(self):
        with self.assertRaisesRegex(ValueError,'four numeric'):publisher.create_manifest(self.apk,'1.2.0','',self.key_file)
        with self.assertRaisesRegex(ValueError,'notes'):publisher.create_manifest(self.apk,'1.2.0.20','x'*2001,self.key_file)

    def tool_output(self,v2=True):
        return [SimpleNamespace(stdout="package: name='com.remotesend.remote_send' versionCode='20' versionName='1.2.0'"),SimpleNamespace(stdout='Verified using v2 scheme (APK Signature Scheme v2): '+str(v2).lower()+'\nV2 Signer: certificate SHA-256 digest: '+self.cert)]

    def test_current_apksigner_v2_certificate_output_is_parsed(self):
        with patch.object(publisher,'android_build_tool',return_value=Path('fixture-tool')),patch.object(publisher.subprocess,'run',side_effect=self.tool_output()):
            self.assertEqual(publisher.apk_metadata(self.apk),(publisher.PACKAGE_NAME,20,'1.2.0',self.cert))

    def test_v1_only_signature_is_not_accepted(self):
        with patch.object(publisher,'android_build_tool',return_value=Path('fixture-tool')),patch.object(publisher.subprocess,'run',side_effect=self.tool_output(False)):
            with self.assertRaisesRegex(ValueError,'v2 signature'):publisher.apk_metadata(self.apk)


if __name__=='__main__':unittest.main()
