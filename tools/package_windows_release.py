#!/usr/bin/env python3
"""Create the single complete Windows portable ZIP for new installs and updates.

Use an explicit production Release bundle (flutter build windows --release
--target=lib/main.dart). No installer, repair kit, user data, or signing key is
embedded. The same resulting ZIP is signed/published by create_windows_update.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import zipfile

from create_windows_update import REQUIRED_PROGRAM_FILES, allowed_program_path

TEST_MARKERS=(b'Isolated Windows shutdown test',b'Isolated Windows update integration')


def file_hash(path):
    with path.open('rb') as stream:return hashlib.file_digest(stream,'sha256').hexdigest()


def assert_regular(path):
    stat=path.lstat()
    if path.is_symlink() or getattr(stat,'st_file_attributes',0)&0x400:
        raise ValueError('Release program files cannot use reparse points')


def pe_machine(path):
    with path.open('rb') as stream:
        header=stream.read(64)
        if len(header)<64 or header[:2]!=b'MZ':raise ValueError('Not a Windows PE program: '+path.name)
        stream.seek(struct.unpack_from('<I',header,60)[0]);pe=stream.read(6)
    if len(pe)!=6 or pe[:4]!=b'PE\0\0':raise ValueError('Invalid Windows PE header: '+path.name)
    return struct.unpack_from('<H',pe,4)[0]


def package_release(bundle,output,version):
    bundle=bundle.resolve();output=output.absolute()
    if not bundle.is_dir():raise ValueError('Release bundle is missing')
    if not re.fullmatch(r'\d+\.\d+\.\d+\.\d+',version):raise ValueError('Expected four-segment version')
    if output.exists():raise ValueError('Refusing to overwrite an existing release')
    if bundle==output.parent or bundle in output.parents:raise ValueError('Output must be outside the program bundle')
    assert_regular(bundle)
    program={}
    # Only root-level program files and Flutter's data tree are distributable;
    # never descend into downloads/backups/other user directories beside them.
    for source in sorted(bundle.iterdir()):
        if source.name=='data':
            assert_regular(source)
            for child in sorted(source.rglob('*')):
                assert_regular(child)
                if child.is_file():program[child.relative_to(bundle).as_posix()]=child
        elif allowed_program_path(source.name):
            assert_regular(source)
            if source.is_file():program[source.name]=source
    missing=REQUIRED_PROGRAM_FILES-program.keys()
    if missing:raise ValueError('Incomplete portable app: '+', '.join(sorted(missing)))
    if any(not allowed_program_path(name) for name in program):raise ValueError('Unsafe program path')
    if len(program)!=len(set(n.lower() for n in program)):raise ValueError('Duplicate Windows paths')
    if any(marker in (bundle/'data/app.so').read_bytes() for marker in TEST_MARKERS):
        raise ValueError('A test AOT entrypoint cannot be delivered')
    for name,source in program.items():
        if '/' not in name and (name.endswith('.exe') or name.lower().endswith('.dll')):
            if pe_machine(source)!=0x8664:raise ValueError('All executable files must be Windows x64: '+name)
    result=subprocess.run(['powershell.exe','-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass',
        '-File',str(Path(__file__).with_name('verify_windows_exe_version.ps1')),
        '-Exe',str(bundle/'remote_send.exe'),'-Version',version],capture_output=True)
    if result.returncode!=0:raise ValueError('EXE version does not match the release version')
    hashes={name:file_hash(source) for name,source in program.items()}
    output.parent.mkdir(parents=True,exist_ok=True)
    temporary=output.with_suffix(output.suffix+'.building')
    try:
        with zipfile.ZipFile(temporary,'w',zipfile.ZIP_DEFLATED,compresslevel=9) as archive:
            for name,source in program.items():archive.write(source,name)
        with zipfile.ZipFile(temporary) as archive:
            if archive.testzip() or set(archive.namelist())!=program.keys():raise ValueError('ZIP CRC/file list mismatch')
            if any(hashlib.sha256(archive.read(n)).hexdigest()!=h for n,h in hashes.items()):raise ValueError('ZIP differs from Release')
        os.replace(temporary,output)
    finally:
        if temporary.exists():temporary.unlink()
    return dict(version=version,archive=str(output),files=len(program),size=output.stat().st_size,
        sha256=file_hash(output),programHashes=hashes,completePortableApp=True)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--bundle',required=True,type=Path)
    parser.add_argument('--output',required=True,type=Path)
    parser.add_argument('--version',required=True)
    parser.add_argument('--report',type=Path)
    args=parser.parse_args()
    report=package_release(args.bundle,args.output,args.version)
    if args.report:
        args.report.parent.mkdir(parents=True,exist_ok=True)
        args.report.write_text(json.dumps(report,indent=2)+'\n',encoding='utf-8')
    print('COMPLETE_WINDOWS_PORTABLE_VERIFIED',args.output,'FILES',report['files'],'BYTES',report['size'],'SHA256',report['sha256'])


if __name__=='__main__':main()
