#!/usr/bin/env python3
"""Verify a Release APK and create a signed, Android-only MeshCentral update manifest.

This does not upload or publish anything. Put the external Ed25519 PEM path in
REMOTESEND_UPDATE_SIGNING_KEY; never place the key in the repository or APK.
"""
import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import zipfile

from cryptography.hazmat.primitives.serialization import (
    Encoding, PublicFormat, load_pem_private_key,
)

APP_ID = 'remotesend'
PACKAGE_NAME = 'com.remotesend.remote_send'
APK_NAME = 'remote_send.apk'
EXPECTED_PUBLIC_KEY = 'Pfej9yq6vBwcRD4MPNsjxMyjHGCXMMTdnPwQJLQbN0I='


def signature_message(version: str, code: int, digest: str, size: int, notes: str) -> bytes:
    return (
        f'RemoteSend-Android-update-v1\n{APP_ID}\nandroid\n{version}\n'
        f'{PACKAGE_NAME}\n{code}\n{APK_NAME}\n{digest.lower()}\n{size}\n'
        f'{base64.b64encode(notes.encode("utf-8")).decode("ascii")}\n'
    ).encode('utf-8')


def android_build_tool(name: str) -> Path:
    roots = [os.environ.get('ANDROID_HOME'), os.environ.get('ANDROID_SDK_ROOT')]
    properties = Path(__file__).resolve().parents[1] / 'android' / 'local.properties'
    if properties.is_file():
        for line in properties.read_text(encoding='utf-8').splitlines():
            if line.startswith('sdk.dir='):
                roots.append(line.split('=', 1)[1].replace('\\\\', '\\'))
    for root in roots:
        if not root:
            continue
        build_tools = Path(root) / 'build-tools'
        if build_tools.is_dir():
            for directory in sorted(build_tools.iterdir(), reverse=True):
                for candidate in (directory / name, directory / (name + '.exe'),
                                  directory / (name + '.bat')):
                    if candidate.is_file():
                        return candidate
    raise ValueError(f'Android build tool {name} is unavailable')


def apk_metadata(apk: Path) -> tuple[str, int, str, str]:
    if not apk.is_file() or apk.stat().st_size <= 0 or apk.stat().st_size > 1024 ** 3:
        raise ValueError('APK does not exist or exceeds 1 GiB')
    with zipfile.ZipFile(apk) as z:
        if z.testzip() is not None or 'lib/arm64-v8a/libapp.so' not in z.namelist():
            raise ValueError('APK failed ZIP CRC or has no arm64 application code')
    aapt = subprocess.run([str(android_build_tool('aapt')), 'dump', 'badging', str(apk)],
                          capture_output=True, text=True, check=True)
    meta = re.search(r"package: name='([^']+)' versionCode='(\d+)' versionName='([^']+)'", aapt.stdout)
    if not meta:
        raise ValueError('APK package identity is missing')
    signer = subprocess.run([str(android_build_tool('apksigner')), 'verify',
                             '--verbose', '--print-certs', str(apk)],
                            capture_output=True, text=True, check=True)
    if not re.search(r'Verified using v2 scheme \(APK Signature Scheme v2\): true', signer.stdout):
        raise ValueError('APK must have Android v2 signature')
    cert = re.search(r'(?:V2 Signer|Signer #1): certificate SHA-256 digest: ([a-fA-F0-9]{64})', signer.stdout)
    if not cert:
        raise ValueError('APK signing certificate is missing')
    return meta.group(1), int(meta.group(2)), meta.group(3), cert.group(1).lower()


def create_manifest(apk: Path, version: str, notes: str, key: Path,
                    previous_apk: Path | None = None) -> dict:
    if not re.fullmatch(r'\d+\.\d+\.\d+\.\d+', version):
        raise ValueError('version must have four numeric segments')
    if len(notes) > 2000 or len(notes.encode('utf-8')) > 8000:
        raise ValueError('release notes exceed the client limit')
    if not key.is_file():
        raise ValueError('external signing key is missing')
    package, code, name, cert = apk_metadata(apk)
    if package != PACKAGE_NAME or code <= 0 or code != int(version.split('.')[-1]) or name != '.'.join(version.split('.')[:3]):
        raise ValueError('APK identity or version does not match the signed manifest')
    if previous_apk is not None:
        old_package, old_code, _, old_cert = apk_metadata(previous_apk)
        if old_package != package or old_cert != cert or code <= old_code:
            raise ValueError('APK is not a compatible update of the previous release')
    private = load_pem_private_key(key.read_bytes(), password=None)
    public = base64.b64encode(private.public_key().public_bytes(Encoding.Raw, PublicFormat.Raw)).decode('ascii')
    if public != EXPECTED_PUBLIC_KEY:
        raise ValueError('signing key does not match the embedded Android client public key')
    with apk.open('rb') as stream:
        sha = hashlib.file_digest(stream, 'sha256').hexdigest()
    message = signature_message(version, code, sha, apk.stat().st_size, notes)
    return {
        'schemaVersion': 1,
        'appId': APP_ID,
        'platform': 'android',
        'packageName': PACKAGE_NAME,
        'version': version,
        'versionCode': code,
        'url': APK_NAME,
        'sha256': sha,
        'size': apk.stat().st_size,
        'notes': notes,
        'signature': base64.b64encode(private.sign(message)).decode('ascii'),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('apk', type=Path)
    parser.add_argument('--version', required=True)
    parser.add_argument('--notes', default='')
    parser.add_argument('--previous-apk', type=Path, help='verify upgrade uses the prior signing cert')
    parser.add_argument('--key', type=Path, default=Path(os.environ.get('REMOTESEND_UPDATE_SIGNING_KEY', '')))
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    manifest = create_manifest(args.apk, args.version, args.notes, args.key, args.previous_apk)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    print(f"Android update manifest ready: {args.output} (version={manifest['version']}, sha256={manifest['sha256']})")

if __name__ == '__main__':
    main()
