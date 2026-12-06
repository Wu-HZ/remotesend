#!/usr/bin/env python3
"""Build the Android arm64 Release with reproducible 16 KiB native alignment.

Cargokit preserves CARGO_ENCODED_RUSTFLAGS before its NDK libgcc workaround.
Set flags only on this Android build process, not in the Pub cache or user SDK.
The publisher independently checks every arm64 ELF and uncompressed ZIP entry.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

from create_android_update import apk_metadata,verify_native_alignment


def android_environment(parent):
    env=dict(parent)
    if env.get('RUSTFLAGS') and not env.get('CARGO_ENCODED_RUSTFLAGS'):
        raise ValueError('Use CARGO_ENCODED_RUSTFLAGS instead of ambiguous RUSTFLAGS for this build')
    flags=[s for s in env.get('CARGO_ENCODED_RUSTFLAGS','').split('\x1f') if s]
    required='link-arg=-Wl,-z,max-page-size=16384'
    if required not in flags:flags.extend(['-C',required])
    env['CARGO_ENCODED_RUSTFLAGS']='\x1f'.join(flags)
    return env


def rejected_compiler_diagnostic(output):
    return 'incompatible version of Kotlin' in output


def main():
    if hasattr(sys.stdout,'reconfigure'):sys.stdout.reconfigure(encoding='utf-8',errors='replace')
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--flutter',default=shutil.which('flutter') or 'flutter')
    parser.add_argument('--output',type=Path)
    parser.add_argument('--report',type=Path)
    parser.add_argument('--previous-apk',type=Path)
    args=parser.parse_args()
    root=Path(__file__).resolve().parents[1]
    match=re.search(r'^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$',(root/'pubspec.yaml').read_text(encoding='utf-8'),re.M)
    if not match:raise ValueError('pubspec version is missing')
    if args.output and args.output.exists():raise ValueError('Refusing to overwrite a delivered candidate')
    flutter=str(Path(args.flutter).resolve()) if Path(args.flutter).is_file() else args.flutter
    built=subprocess.run([flutter,'build','apk','--release','--no-pub','--target=lib/main.dart','--target-platform','android-arm64'],cwd=root,env=android_environment(os.environ),stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,encoding='utf-8',errors='replace')
    print(built.stdout,end='')
    built.check_returncode()
    if rejected_compiler_diagnostic(built.stdout):
        raise ValueError('Kotlin metadata diagnostic prevents release verification, even if Gradle returned zero')
    apk=root/'build/app/outputs/flutter-apk/app-release.apk'
    package,code,name,cert=apk_metadata(apk)
    if package!='com.remotesend.remote_send' or name!=match[1] or code!=int(match[2]):raise ValueError('APK identity/version does not match source')
    if args.previous_apk:
        old_package,old_code,_,old_cert=apk_metadata(args.previous_apk,require_16k=False)
        if old_package!=package or old_cert!=cert or old_code>=code:raise ValueError('APK cannot update the previous release')
    alignment=verify_native_alignment(apk)
    if args.output:
        args.output.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(apk,args.output);apk=args.output
    with apk.open('rb') as stream:sha=hashlib.file_digest(stream,'sha256').hexdigest()
    result=dict(version=name+'.'+str(code),packageName=package,versionCode=code,versionName=name,certificateSha256=cert,v2Verified=True,elfAndZip16kVerified=True,nativeLibraries=alignment,size=apk.stat().st_size,sha256=sha,path=str(apk.resolve()),published=False)
    if args.report:
        args.report.parent.mkdir(parents=True,exist_ok=True);args.report.write_text(json.dumps(result,indent=2)+'\n',encoding='utf-8')
    print('ANDROID_RELEASE_VERIFIED',apk,'BYTES',result['size'],'SHA256',sha,'ARM64_16K_AND_V2_OK')


if __name__=='__main__':main()
