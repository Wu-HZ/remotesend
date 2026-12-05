#!/usr/bin/env python3
"""Package the standalone compatibility helper with signed app data and licenses."""
import argparse
import hashlib
from importlib import metadata
from pathlib import Path
import sys
import zipfile

import repair_legacy_windows_update as repair


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--package',required=True,type=Path)
    parser.add_argument('--manifest',required=True,type=Path)
    parser.add_argument('--repair-exe',required=True,type=Path)
    parser.add_argument('--output',required=True,type=Path)
    args=parser.parse_args()
    repair.verify_package(args.package,args.manifest)
    if args.output.exists():raise ValueError('Refusing to overwrite an existing delivery kit')
    root=Path(__file__).resolve().parents[1]
    entries={
        'RemoteSendUpdateRepair.exe':args.repair_exe.read_bytes(),
        'Update-RemoteSend.ps1':(root/'tools/legacy_windows_update_gui.ps1').read_bytes(),
        '开始更新.cmd':b'@echo off\r\npowershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Update-RemoteSend.ps1"\r\n',
        'README.txt':b'\xef\xbb\xbf'+(root/'docs/legacy-windows-update-readme.txt').read_text(encoding='utf-8-sig').encode('utf-8'),
        'remote_send.zip':args.package.read_bytes(),
        'app-update.json':args.manifest.read_bytes(),
        'LICENSES/RemoteSend.txt':(root/'LICENSE').read_bytes(),
    }
    python_license=Path(sys.base_prefix)/'LICENSE.txt'
    if not python_license.is_file():raise ValueError('Python runtime license is unavailable')
    entries['LICENSES/Python.txt']=python_license.read_bytes()
    notices=[]
    for name in ['PyInstaller','pyinstaller-hooks-contrib','cryptography','altgraph','cffi','pycparser','packaging','pefile','pywin32-ctypes']:
        try:dist=metadata.distribution(name)
        except metadata.PackageNotFoundError:continue
        notices.append(f'{name} {dist.version}')
        for item in dist.files or []:
            text=str(item).lower()
            if ('license' in text or 'copying' in text) and '.dist-info/' in text.replace('\\','/'):
                source=Path(dist.locate_file(item))
                if source.is_file():entries[f'LICENSES/{name}/{source.name}']=source.read_bytes()
    if not any(n.startswith('LICENSES/cryptography/') for n in entries):raise ValueError('cryptography license is unavailable')
    entries['THIRD-PARTY-NOTICES.txt']=('Bundled runtime/build component license notices\r\n'+ '\r\n'.join(notices)+'\r\nSee LICENSES/ for complete texts.\r\n').encode('utf-8')
    entries['SHA256SUMS.txt']=''.join(hashlib.sha256(data).hexdigest()+'  '+name+'\n' for name,data in entries.items()).encode('utf-8')
    if not entries['Update-RemoteSend.ps1'].startswith(b'\xef\xbb\xbf'):raise ValueError('GUI bootstrap requires UTF-8 BOM')
    args.output.parent.mkdir(parents=True,exist_ok=True)
    with zipfile.ZipFile(args.output,'w',zipfile.ZIP_DEFLATED,compresslevel=9) as archive:
        for name,data in entries.items():archive.writestr(name,data)
    with zipfile.ZipFile(args.output) as archive:
        if archive.testzip() is not None or set(archive.namelist())!=set(entries):raise ValueError('Kit CRC or file list mismatch')
        if any(archive.read(name)!=data for name,data in entries.items()):raise ValueError('Kit contents changed')
    with args.output.open('rb') as stream:digest=hashlib.file_digest(stream,'sha256').hexdigest()
    print('STANDALONE_KIT_VERIFIED',args.output,'FILES',len(entries),'BYTES',args.output.stat().st_size,'SHA256',digest)


if __name__=='__main__':main()
