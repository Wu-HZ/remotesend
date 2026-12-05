#!/usr/bin/env python3
"""Create a signed RemoteSend MeshCentral manifest for a verified Windows ZIP.

This only creates local files. Publishing must upload the ZIP first, verify
remote SHA-256, then atomically publish app-update.json LAST. The signing key
must be an external PEM file; never copy it into the repository or ZIP.
"""
import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile

from cryptography.hazmat.primitives.serialization import (
    Encoding, PublicFormat, load_pem_private_key,
)

APP_ID = "remotesend"
ZIP_NAME = "remote_send.zip"
EXPECTED_PUBLIC_KEY = "Pfej9yq6vBwcRD4MPNsjxMyjHGCXMMTdnPwQJLQbN0I="
RESERVED_NAME = re.compile(r"^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)", re.I)
UNSAFE_SEGMENT = re.compile(r'[<>:"\\|?*\x00-\x1f\x7f]')
# One complete portable app is used for both first installation and updating.
# In particular, a developer machine's global VC runtime must not hide missing
# app-local dependencies in a release intended for a fresh Windows machine.
REQUIRED_PROGRAM_FILES = {
    'remote_send.exe', 'flutter_windows.dll', 'data/app.so', 'data/icudtl.dat',
    'data/flutter_assets/AssetManifest.bin',
    'data/flutter_assets/assets/windows_update_helper.ps1',
    'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll',
}


def allowed_program_path(name: str) -> bool:
    if not name or name.startswith('/') or '\\' in name or '//' in name or name.endswith('/'):
        return False
    parts = name.split('/')
    if any(not part or part in ('.', '..') or part.endswith(('.', ' ')) or
           UNSAFE_SEGMENT.search(part) or RESERVED_NAME.match(part) for part in parts):
        return False
    if len(parts) == 1:
        return name in ('remote_send.exe', 'native_assets.json') or name.lower().endswith('.dll')
    return parts[0] == 'data'


def signature_message(version: str, digest: str, size: int, notes: str) -> bytes:
    return (
        "RemoteSend-Windows-update-v1\n"
        f"{APP_ID}\nwindows\n{version}\n{ZIP_NAME}\n{digest.lower()}\n{size}\n"
        f"{base64.b64encode(notes.encode('utf-8')).decode('ascii')}\n"
    ).encode("utf-8")


def create_manifest(archive: Path, version: str, notes: str, key: Path) -> dict:
    if not re.fullmatch(r"\d+\.\d+\.\d+\.\d+", version):
        raise ValueError("version must be a four-segment numeric Windows version")
    if not archive.is_file() or archive.stat().st_size <= 0:
        raise ValueError("ZIP does not exist or is empty")
    if not key.is_file():
        raise ValueError("external signing key is missing")
    if len(notes) > 2000 or archive.stat().st_size > 1024 * 1024 * 1024:
        raise ValueError("release notes or ZIP exceed client limits")
    with zipfile.ZipFile(archive) as z:
        names = set(z.namelist())
        if (z.testzip() is not None or
            not REQUIRED_PROGRAM_FILES <= names or
            len(names) != len(z.namelist())):
            raise ValueError("incomplete Windows portable ZIP (runtime/assets missing) or invalid archive")
        app_code = z.read('data/app.so')
        if any(marker in app_code for marker in (
            b'Isolated Windows shutdown test', b'Isolated Windows update integration',
        )):
            raise ValueError('test probe AOT is not a releasable RemoteSend app')
        if any(
            not allowed_program_path(info.filename) or
            (info.external_attr >> 16) & 0xF000 == 0xA000
            for info in z.infolist()
        ):
            raise ValueError("ZIP includes unsafe or user-data paths")
        with tempfile.TemporaryDirectory(prefix="remotesend-exe-check-") as temp:
            extracted = Path(temp) / "remote_send.exe"
            extracted.write_bytes(z.read("remote_send.exe"))
            result = subprocess.run([
                "powershell.exe", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
                "-File", str(Path(__file__).with_name("verify_windows_exe_version.ps1")),
                "-Exe", str(extracted), "-Version", version,
            ], capture_output=True)
            if result.returncode != 0:
                raise ValueError("Windows EXE FileVersion does not match the requested version")
    digest = hashlib.sha256()
    with archive.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            digest.update(chunk)
    message = signature_message(version, digest.hexdigest(), archive.stat().st_size, notes)
    private_key = load_pem_private_key(key.read_bytes(), password=None)
    public_key = base64.b64encode(private_key.public_key().public_bytes(
        Encoding.Raw, PublicFormat.Raw,
    )).decode("ascii")
    if public_key != EXPECTED_PUBLIC_KEY:
        raise ValueError("signing key does not match the embedded application public key")
    signature = private_key.sign(message)
    if len(signature) != 64:
        raise ValueError("unexpected Ed25519 signature size")
    return {
        "schemaVersion": 1,
        "appId": APP_ID,
        "platform": "windows",
        "version": version,
        "url": ZIP_NAME,
        "sha256": digest.hexdigest(),
        "size": archive.stat().st_size,
        "notes": notes,
        "signature": base64.b64encode(signature).decode("ascii"),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path, help="verified Windows Release ZIP")
    parser.add_argument("--version", required=True, help="e.g. 1.2.0.7 for pubspec 1.2.0+7")
    parser.add_argument("--notes", default="", help="plain-text release notes")
    parser.add_argument("--key", type=Path, default=Path(os.environ.get("REMOTESEND_UPDATE_SIGNING_KEY", "")))
    parser.add_argument("--output", type=Path, required=True, help="local app-update.json output")
    args = parser.parse_args()
    manifest = create_manifest(args.archive, args.version, args.notes, args.key)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Manifest ready: {args.output} ({manifest['version']}, SHA-256 {manifest['sha256']})")


if __name__ == "__main__":
    main()
