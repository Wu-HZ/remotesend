#!/usr/bin/env python3
"""Maintainer-only legacy regression/recovery tool, not an end-user package.

All users receive the same complete portable ZIP. This test/maintenance tool
verifies a signed package and pins a known legacy process before requesting
ordinary WM_CLOSE. It never terminates a process or manufactures exit code 0.
Modern clients must use the normal app-confirmed update path.
"""
import argparse
import base64
import ctypes
from ctypes import wintypes
from datetime import datetime
import hashlib
import json
import os
from pathlib import Path
import queue
import re
import shutil
import struct
import subprocess
import sys
import threading
import time
import uuid
import zipfile

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey
import create_windows_update as publisher

PUBLIC_KEY = publisher.EXPECTED_PUBLIC_KEY


def file_sha256(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').digest()


def version_tuple(value):
    if not isinstance(value, str) or not re.fullmatch(r'\d+\.\d+\.\d+\.\d+', value):
        raise ValueError('Invalid four-part update version')
    return tuple(map(int, value.split('.')))


def legacy_version_allowed(version):
    return version[:3] == (1, 2, 0) and 1 <= version[3] <= 15


def verify_package(package, manifest_file):
    manifest = json.loads(manifest_file.read_text(encoding='utf-8-sig'))
    if (manifest.get('schemaVersion') != 1 or manifest.get('appId') != 'remotesend' or
        manifest.get('platform') != 'windows' or manifest.get('url') != 'remote_send.zip'):
        raise ValueError('Wrong Windows update identity')
    version = version_tuple(manifest.get('version'))
    if version < (1, 2, 0, 16):
        raise ValueError('Migration target must contain the fixed native shutdown')
    if (type(manifest.get('size')) is not int or not 0 < manifest['size'] <= 1024**3 or
        not isinstance(manifest.get('sha256'), str) or not re.fullmatch('[a-f0-9]{64}', manifest['sha256']) or
        not isinstance(manifest.get('notes'), str) or len(manifest['notes']) > 2000):
        raise ValueError('Invalid signed package fields')
    try:
        Ed25519PublicKey.from_public_bytes(base64.b64decode(PUBLIC_KEY, validate=True)).verify(
            base64.b64decode(manifest['signature'], validate=True),
            publisher.signature_message(manifest['version'], manifest['sha256'], manifest['size'], manifest['notes']))
    except InvalidSignature:
        raise ValueError('Invalid update signature; no installed file was changed') from None
    if package.stat().st_size != manifest['size'] or file_sha256(package).hex() != manifest['sha256']:
        raise ValueError('Package size or SHA-256 mismatch')
    with zipfile.ZipFile(package) as archive:
        entries = archive.infolist()
        if len(entries) > 4096 or sum(e.file_size for e in entries) > 512 * 1024**2:
            raise ValueError('Package exceeds extraction limits')
        names = [e.filename for e in entries]
        if (len({n.lower() for n in names}) != len(names) or
            not {'remote_send.exe', 'flutter_windows.dll', 'data/app.so',
                 'data/flutter_assets/assets/windows_update_helper.ps1'} <= set(names) or
            any(not publisher.allowed_program_path(e.filename) or (e.external_attr >> 16) & 0xf000 == 0xa000 for e in entries) or
            archive.testzip() is not None):
            raise ValueError('Unsafe or incomplete program package')
        if PUBLIC_KEY == publisher.EXPECTED_PUBLIC_KEY and any(marker in archive.read('data/app.so') for marker in (
            b'Isolated Windows shutdown test', b'Isolated Windows update integration')):
            raise ValueError('A test driver is not a production migration package')
    return manifest


def file_version(path):
    version = ctypes.WinDLL('version', use_last_error=True)
    version.GetFileVersionInfoSizeW.argtypes = [wintypes.LPCWSTR, ctypes.POINTER(wintypes.DWORD)]
    version.GetFileVersionInfoSizeW.restype = wintypes.DWORD
    unused = wintypes.DWORD()
    size = version.GetFileVersionInfoSizeW(str(path), ctypes.byref(unused))
    if not size: raise OSError(ctypes.get_last_error(), 'Cannot read EXE version')
    data = ctypes.create_string_buffer(size)
    version.GetFileVersionInfoW.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, ctypes.c_void_p]
    if not version.GetFileVersionInfoW(str(path), 0, size, data): raise OSError('Cannot read version data')
    pointer = ctypes.c_void_p(); length = wintypes.UINT()
    version.VerQueryValueW.argtypes = [ctypes.c_void_p, wintypes.LPCWSTR, ctypes.POINTER(ctypes.c_void_p), ctypes.POINTER(wintypes.UINT)]
    if not version.VerQueryValueW(data, '\\', ctypes.byref(pointer), ctypes.byref(length)): raise OSError('Missing fixed EXE version')
    fields = struct.unpack('<13I', ctypes.string_at(pointer, 52))
    if fields[0] != 0xfeef04bd: raise ValueError('Invalid EXE version resource')
    return (fields[2] >> 16, fields[2] & 65535, fields[3] >> 16, fields[3] & 65535)


def ordinary_path(path):
    kernel = ctypes.WinDLL('kernel32', use_last_error=True)
    kernel.GetFileAttributesW.argtypes = [wintypes.LPCWSTR]
    kernel.GetFileAttributesW.restype = wintypes.DWORD
    for current in (path, *path.parents):
        attributes = kernel.GetFileAttributesW(str(current))
        if attributes != 0xffffffff and attributes & 0x400:
            raise ValueError('Reparse points are not allowed for migration')


def assert_install_not_running(install):
    kernel = ctypes.WinDLL('kernel32', use_last_error=True)
    kernel.K32EnumProcesses.argtypes = [ctypes.c_void_p, wintypes.DWORD, ctypes.POINTER(wintypes.DWORD)]
    kernel.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
    kernel.OpenProcess.restype = wintypes.HANDLE
    kernel.QueryFullProcessImageNameW.argtypes = [wintypes.HANDLE, wintypes.DWORD, wintypes.LPWSTR, ctypes.POINTER(wintypes.DWORD)]
    kernel.CloseHandle.argtypes = [wintypes.HANDLE]
    pids = (wintypes.DWORD * 65536)(); used = wintypes.DWORD()
    if not kernel.K32EnumProcesses(pids, ctypes.sizeof(pids), ctypes.byref(used)):
        raise OSError('Cannot verify that the installation is stopped')
    expected = (install/'remote_send.exe').resolve()
    for pid in pids[:used.value // ctypes.sizeof(wintypes.DWORD)]:
        handle = kernel.OpenProcess(0x1000, False, pid)
        if not handle: continue
        try:
            buffer = ctypes.create_unicode_buffer(32768); size = wintypes.DWORD(len(buffer))
            if kernel.QueryFullProcessImageNameW(handle, 0, buffer, ctypes.byref(size)) and Path(buffer.value).resolve() == expected:
                raise ValueError('The selected installation is running; use the explicit PID migration, not offline mode')
        finally: kernel.CloseHandle(handle)


class OfflineLegacy:
    def __init__(self, install):
        self.install = install
        self.pid = os.getpid()
        self.version = file_version(install/'remote_send.exe')
        if not legacy_version_allowed(self.version):
            raise ValueError('This installation already has a modern updater; use app-confirmed update')
        self.assert_identity()

    def assert_identity(self):
        assert_install_not_running(self.install)
        if file_version(self.install/'remote_send.exe') != self.version:
            raise ValueError('Selected installation changed during migration')

    def close(self): pass


def post_normal_close(process_id):
    user=ctypes.WinDLL('user32',use_last_error=True)
    callback=ctypes.WINFUNCTYPE(wintypes.BOOL,wintypes.HWND,wintypes.LPARAM)
    user.GetWindowThreadProcessId.argtypes=[wintypes.HWND,ctypes.POINTER(wintypes.DWORD)]
    user.GetClassNameW.argtypes=[wintypes.HWND,wintypes.LPWSTR,ctypes.c_int]
    windows=[]
    def visit(hwnd,_):
        owner=wintypes.DWORD();user.GetWindowThreadProcessId(hwnd,ctypes.byref(owner))
        name=ctypes.create_unicode_buffer(128);user.GetClassNameW(hwnd,name,len(name))
        if owner.value==process_id and name.value=='FLUTTER_RUNNER_WIN32_WINDOW':windows.append(hwnd)
        return True
    user.EnumWindows.argtypes=[callback,wintypes.LPARAM];user.EnumWindows(callback(visit),0)
    if len(windows)!=1:raise ValueError('No unique RemoteSend window to close normally')
    owner=wintypes.DWORD();user.GetWindowThreadProcessId(windows[0],ctypes.byref(owner))
    if owner.value!=process_id:raise ValueError('Window identity changed')
    user.PostMessageW.argtypes=[wintypes.HWND,wintypes.UINT,wintypes.WPARAM,wintypes.LPARAM]
    if not user.PostMessageW(windows[0],0x10,0,0):raise OSError('Normal close request was not delivered')


class LegacyProcess:
    def __init__(self, pid, install):
        if type(pid) is not int or pid <= 0: raise ValueError('A positive, explicit legacy PID is required')
        self.kernel = ctypes.WinDLL('kernel32', use_last_error=True)
        k = self.kernel
        k.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
        k.OpenProcess.restype = wintypes.HANDLE
        self.handle = k.OpenProcess(0x1000 | 0x100000, False, pid)
        if not self.handle: raise OSError(ctypes.get_last_error(), 'Cannot pin legacy process')
        self.pid, self.exe = pid, (install/'remote_send.exe').resolve()
        try:
            k.QueryFullProcessImageNameW.argtypes = [wintypes.HANDLE, wintypes.DWORD, wintypes.LPWSTR, ctypes.POINTER(wintypes.DWORD)]
            k.GetExitCodeProcess.argtypes = [wintypes.HANDLE, ctypes.POINTER(wintypes.DWORD)]
            k.WaitForSingleObject.argtypes = [wintypes.HANDLE, wintypes.DWORD]
            k.WaitForSingleObject.restype = wintypes.DWORD
            k.CloseHandle.argtypes = [wintypes.HANDLE]
            self.assert_identity()
            self.version = file_version(self.exe)
            if not legacy_version_allowed(self.version):
                raise ValueError('Refusing legacy recovery: this is not a supported legacy build; use app-confirmed update')
        except Exception:
            self.close(); raise

    def assert_identity(self):
        buffer = ctypes.create_unicode_buffer(32768); size = wintypes.DWORD(len(buffer))
        if not self.kernel.QueryFullProcessImageNameW(self.handle, 0, buffer, ctypes.byref(size)):
            raise OSError('Cannot verify running image')
        code = wintypes.DWORD()
        if not self.kernel.GetExitCodeProcess(self.handle, ctypes.byref(code)) or code.value != 259:
            raise ValueError('Legacy process is no longer the live pinned process')
        if Path(buffer.value).resolve() != self.exe:
            raise ValueError('Process image does not match the selected installation')

    def approved_stop(self):
        self.assert_identity()
        if file_version(self.exe) != self.version: raise ValueError('Image version changed during migration')
        post_normal_close(self.pid)
        if self.kernel.WaitForSingleObject(self.handle, 30000) != 0: raise TimeoutError('Normal close did not finish; no force stop attempted')
        code = wintypes.DWORD()
        if not self.kernel.GetExitCodeProcess(self.handle, ctypes.byref(code)) or code.value != 0:
            raise RuntimeError('Legacy process did not exit normally')

    def close(self):
        if self.handle:
            self.kernel.CloseHandle(self.handle); self.handle = None


def read_json(path):
    try: return json.loads(path.read_text(encoding='utf-8-sig'))
    except (OSError, ValueError): return {}


def start_helper(stage, install, manifest, pid, status):
    token = str(uuid.uuid4())
    parameters = dict(InstallDir=str(install), StageDir=str(stage), Version=manifest['version'],
                      ProcessIdToWait=str(pid), StatusFile=str(status), LaunchToken=token,
                      HandoffFile=str(stage/'handoff.json'))
    request = stage/'launch-request.json'; request.write_text(json.dumps(parameters), encoding='utf-8')
    entry = stage/'start-update.ps1'
    entry.write_text("\ufeffparam([string]$RequestFile)\n$ErrorActionPreference='Stop'\n$r=[IO.File]::ReadAllText($RequestFile,[Text.Encoding]::UTF8)|ConvertFrom-Json\n$p=@{}\nforeach($k in @('InstallDir','StageDir','Version','ProcessIdToWait','StatusFile','LaunchToken','HandoffFile')){$p[$k]=$r.$k}\n& (Join-Path $PSScriptRoot 'apply-update.ps1') @p\n", encoding='utf-8')
    literal = lambda value: "'" + str(value).replace("'", "''") + "'"
    powershell = Path(os.environ['SystemRoot'])/'System32/WindowsPowerShell/v1.0/powershell.exe'
    arguments = ['-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File','"'+str(entry)+'"','-RequestFile','"'+str(request)+'"']
    bootstrap = stage/'spawn-update.ps1'
    bootstrap.write_text('\ufeff$p=Start-Process -FilePath '+literal(powershell)+' -ArgumentList @('+','.join(map(literal, arguments))+') -WindowStyle Hidden -PassThru;[Console]::Out.WriteLine($p.Id)', encoding='utf-8')
    errors = (stage/'bootstrap-error.log').open('wb')
    process = subprocess.Popen([str(powershell),'-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File',str(bootstrap)], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=errors, text=True)
    received = queue.Queue()
    threading.Thread(target=lambda: received.put(process.stdout.readline()), daemon=True).start()
    try:
        try: helper_pid = int(received.get(timeout=20).strip())
        except (queue.Empty, ValueError):
            process.kill(); raise RuntimeError('Legacy helper did not start') from None
        process.stdout.close()
    finally: errors.close()
    for _ in range(200):
        reply = read_json(stage/'handoff.json')
        if reply.get('launchToken') == token and reply.get('helperPid') == helper_pid:
            if reply.get('status') == 'waiting': return helper_pid
            if reply.get('status') in ('failed','cancelled'): raise RuntimeError('Legacy helper rejected migration; inspect recovery log')
        time.sleep(.1)
    raise TimeoutError('Legacy helper did not acknowledge readiness')


def repair(package, manifest_file, install, pid, *, confirmed_idle=False, recovery_root=None):
    if os.name != 'nt': raise RuntimeError('Windows is required')
    if not confirmed_idle: raise ValueError('Explicit confirmation that work is saved and transfers are idle is required')
    install = install.absolute(); ordinary_path(install)
    manifest = verify_package(package, manifest_file)
    legacy = OfflineLegacy(install) if pid is None else LegacyProcess(pid, install)
    stage = None; stopped = False
    try:
        if version_tuple(manifest['version']) <= legacy.version: raise ValueError('Migration cannot downgrade')
        recovery = (recovery_root or Path(os.environ['LOCALAPPDATA'])/'RemoteSend/recovery') / ('legacy-'+datetime.now().strftime('%Y%m%d-%H%M%S')+'-'+uuid.uuid4().hex[:8])
        stage = recovery/'stage'; app = stage/'app'; app.mkdir(parents=True)
        with zipfile.ZipFile(package) as archive:
            names = archive.namelist()
            for name in names:
                output = app/name; output.parent.mkdir(parents=True, exist_ok=True); output.write_bytes(archive.read(name))
                source = install/name
                ordinary_path(source)
                if source.is_file():
                    backup = recovery/'original-program'/name; backup.parent.mkdir(parents=True, exist_ok=True); shutil.copy2(source, backup)
            helper = archive.read('data/flutter_assets/assets/windows_update_helper.ps1').decode('utf-8-sig')
        if file_version(app/'remote_send.exe') != version_tuple(manifest['version']): raise ValueError('Staged EXE does not match the signed version')
        for name in ('config.json', 'window_state.json'):
            source = install/name
            ordinary_path(source)
            if source.is_file():
                backup = recovery/'private-user-backup'/name; backup.parent.mkdir(parents=True, exist_ok=True); shutil.copy2(source, backup)
        (stage/'files.json').write_text(json.dumps(names), encoding='utf-8')
        (stage/'apply-update.ps1').write_bytes(b'\xef\xbb\xbf'+helper.encode('utf-8'))
        status = recovery/'update-status.json'
        helper_pid = start_helper(stage, install, manifest, legacy.pid, status)
        legacy.assert_identity()
        if pid is None:
            # The CLI is the pinned parent in offline mode. It exits normally
            # after this response; the caller must audit the final status,
            # installed file hashes and the actual installation's new process.
            stopped = True
            return dict(status='handoff-ready', version=manifest['version'],
                        sourceVersion='.'.join(map(str, legacy.version)),
                        helperPid=helper_pid, recoveryDirectory=str(recovery))
        legacy.approved_stop(); stopped = True
        for _ in range(900):
            result = read_json(status)
            if result.get('status') in ('completed','completed_with_exit_error','failed','cancelled'): break
            time.sleep(.1)
        else: raise TimeoutError('Migration has not reported a final result; retain the recovery folder')
        if result.get('status') != 'completed' or result.get('previousExitCode', 0) != 0:
            raise RuntimeError('Migration was not clean; retain the recovery folder and update logs')
        with zipfile.ZipFile(package) as archive:
            if any(not (install/name).is_file() or hashlib.sha256(archive.read(name)).digest() != file_sha256(install/name) for name in names):
                raise RuntimeError('Installed files differ from signed package')
        report = dict(status='completed', sourceVersion='.'.join(map(str,legacy.version)), version=manifest['version'], previousExitCode=0,
                      helperPid=helper_pid, recoveryDirectory=str(recovery), programFiles=len(names))
        (recovery/'migration-result.json').write_text(json.dumps(report, indent=2)+'\n', encoding='utf-8')
        return report
    finally:
        if not stopped and stage is not None:
            (stage/'cancel-update').write_text('cancel', encoding='utf-8')
        legacy.close()


def main():
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, 'reconfigure'): stream.reconfigure(encoding='utf-8')
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--package', required=True, type=Path)
    parser.add_argument('--manifest', required=True, type=Path)
    parser.add_argument('--install-dir', required=True, type=Path)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--pid', type=int)
    mode.add_argument('--offline', action='store_true', help='the selected legacy installation is not running; no application process will be terminated')
    parser.add_argument('--confirm-idle-close', action='store_true', help='I have saved my work and confirmed all transfers are idle; I authorize the targeted legacy process to close')
    args = parser.parse_args()
    try:
        result = repair(args.package, args.manifest, args.install_dir, args.pid, confirmed_idle=args.confirm_idle_close)
    except Exception as error:
        parser.exit(1, 'Migration refused/failed: '+str(error)+'\n')
    print(json.dumps(result))


if __name__ == '__main__': main()
