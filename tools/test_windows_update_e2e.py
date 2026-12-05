#!/usr/bin/env python3
"""Actual complete RemoteSend UI update + controlled legacy migration.

Only dedicated AOT integration drivers may run. Production config/vault/prefs
are never copied. UIA invokes the real install button; the production updater,
HTTPS client, Ed25519 verification, extraction, helper and runner all execute.
A per-run test-only signing key is in memory, never the production private key.
"""
import argparse
import base64
import ctypes
from ctypes import wintypes
from datetime import datetime
import hashlib
import http.server
import json
import os
from pathlib import Path
import re
import shutil
import socket
import socketserver
import select
import subprocess
import sys
import tempfile
import threading
import time
import uuid
import zipfile
from urllib.parse import urlsplit

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat
import create_windows_update as publisher
import repair_legacy_windows_update as legacy

ROOT=Path(__file__).resolve().parents[1]
MARKER=b'Isolated Windows update integration'


class _ConnectHandler(socketserver.BaseRequestHandler):
    def handle(self):
        header=b''
        while b'\r\n\r\n' not in header and len(header)<16384:
            data=self.request.recv(4096)
            if not data:return
            header+=data
        line=header.split(b'\r\n',1)[0].decode('ascii','replace')
        if line.split(' ')[:2]!=['CONNECT','172.16.100.250:8443']:
            self.request.sendall(b'HTTP/1.1 403 Forbidden\r\n\r\n');return
        # A tunnel, not a TLS mock/downloader: the real Dart HttpClient still
        # negotiates HTTPS with MeshCentral and verifies the signed payload.
        with socket.create_connection(('172.16.100.250',8443),timeout=15) as remote:
            self.request.sendall(b'HTTP/1.1 200 Connection Established\r\n\r\n')
            remote.settimeout(None)
            while True:
                readable,_,_=select.select([self.request,remote],[],[],60)
                if not readable:return
                for source in readable:
                    data=source.recv(65536)
                    if not data:return
                    (remote if source is self.request else self.request).sendall(data)


class _GotifyHandler(http.server.BaseHTTPRequestHandler):
    protocol_version='HTTP/1.1'
    def log_message(self,*args):pass
    def handle(self):
        try:super().handle()
        except (ConnectionResetError,ConnectionAbortedError,BrokenPipeError):pass
    def reply(self,value):
        body=json.dumps(value).encode();self.send_response(200);self.send_header('Content-Type','application/json');self.send_header('Content-Length',str(len(body)));self.end_headers();self.wfile.write(body)
    def do_POST(self):
        self.rfile.read(int(self.headers.get('Content-Length','0')))
        self.server.counter+=1
        self.reply(dict(id=self.server.counter,appid=1,title='isolated control',message='control',priority=-2,date=datetime.utcnow().isoformat()+'Z'))
    def do_DELETE(self):self.reply({})
    def do_GET(self):
        if urlsplit(self.path).path!='/stream':self.reply(dict(messages=[],paging={}));return
        accept=base64.b64encode(hashlib.sha1((self.headers['Sec-WebSocket-Key']+'258EAFA5-E914-47DA-95CA-C5AB0DC85B11').encode()).digest()).decode()
        self.send_response(101);self.send_header('Upgrade','websocket');self.send_header('Connection','Upgrade');self.send_header('Sec-WebSocket-Accept',accept);self.end_headers()
        try:
            while True:
                header=self.rfile.read(2)
                if len(header)!=2:return
                opcode=header[0]&15;length=header[1]&127
                if length==126:length=int.from_bytes(self.rfile.read(2),'big')
                elif length==127:length=int.from_bytes(self.rfile.read(8),'big')
                mask=self.rfile.read(4) if header[1]&128 else b''
                payload=self.rfile.read(length)
                if mask:payload=bytes(c^mask[i%4] for i,c in enumerate(payload))
                if opcode==8:return
                if opcode==9:self.wfile.write(bytes([0x8a,len(payload)])+payload);self.wfile.flush()
        except (ConnectionError,OSError):return


class _GotifyServer(http.server.ThreadingHTTPServer):
    daemon_threads=True
    counter=0


class _Tunnel(socketserver.ThreadingTCPServer):
    allow_reuse_address=True
    daemon_threads=True


def digest(path):
    with path.open('rb') as stream:return hashlib.file_digest(stream,'sha256').hexdigest()


def events(install):
    output=[]
    for file in install.glob('update-e2e-*.jsonl'):
        for line in file.read_text(encoding='utf-8',errors='replace').splitlines():
            try:output.append(json.loads(line))
            except ValueError:pass
    return output


def until(predicate, timeout=120):
    deadline=time.monotonic()+timeout
    while time.monotonic()<deadline:
        value=predicate()
        if value:return value
        time.sleep(.1)
    raise TimeoutError('Isolated full-app update did not reach its expected state')


def program_names(archive):
    return [i.filename for i in archive.infolist() if not i.is_dir() and publisher.allowed_program_path(i.filename)]


def unpack_program(package, directory):
    directory.mkdir(parents=True)
    with zipfile.ZipFile(package) as archive:
        names=archive.namelist()
        if len(names)!=len(set(n.lower() for n in names)) or any(not publisher.allowed_program_path(n) for n in names):raise ValueError('Unsafe source bundle')
        archive.extractall(directory)


def package_driver(bundle, target):
    if MARKER not in (bundle/'data/app.so').read_bytes():raise ValueError('Not the dedicated full-app integration driver')
    with zipfile.ZipFile(target,'w',zipfile.ZIP_DEFLATED,compresslevel=6) as archive:
        for source in sorted(bundle.rglob('*')):
            name=source.relative_to(bundle).as_posix()
            if source.is_file() and publisher.allowed_program_path(name):archive.write(source,name)


def prepare_profile(install, url, public, auto_download, proxy, gotify_url):
    (install/'update-e2e.json').write_text(json.dumps(dict(isolatedTest=True,installDirectory=str(install),manifestUrl=url,publicKey=public,proxy=proxy)),encoding='utf-8')
    (install/'config.json').write_text(json.dumps(dict(version=18,servers=[],portableMode=True,downloadLocation=str(install/'Downloads'),
        windowsUpdateManifestUrl=url,windowsAutoDownloadUpdates=auto_download,localName='UI E2E sentinel',locale='en',themeMode='dark',
        primaryColor=4281554287,useDynamicColor=False,localUploadApiEnabled=False,gotify=dict(enabled=True,deviceId='isolated-e2e-device',serverUrl=gotify_url,appToken='e2e-app',clientToken='e2e-client'))),encoding='utf-8')
    (install/'window_state.json').write_text(json.dumps(dict(x=180,y=100,width=620,height=760,isMaximized=False)),encoding='utf-8')
    (install/'Downloads').mkdir();(install/'Downloads/personal.txt').write_text('preserve this download',encoding='utf-8')


def start(install):
    if MARKER not in (install/'data/app.so').read_bytes():raise ValueError('Refusing to start a production app')
    out=(install/'driver.stdout.log').open('ab');err=(install/'driver.stderr.log').open('ab')
    child=subprocess.Popen([str(install/'remote_send.exe')],cwd=install,stdin=subprocess.DEVNULL,stdout=out,stderr=err)
    out.close();err.close();return child


def ready(install, child, phase):
    def check():
        if child.poll() is not None:raise RuntimeError(f'Full app exited before ready: {child.returncode:#x}')
        latest=next((e for e in reversed(events(install)) if e.get('pid')==child.pid and e.get('event')=='update-state'),None)
        if latest and latest.get('phase')=='failed':raise RuntimeError('Full-app updater failed: '+str(latest.get('message')))
        return latest if latest and latest.get('phase')==phase else None
    return until(check)


def config_snapshot(install):
    return {name:(install/name).read_bytes() for name in ('config.json','window_state.json','Downloads/personal.txt')}


def assert_preserved(install,before):
    for name,value in before.items():
        actual=(install/name).read_bytes()
        if name.endswith('.json'):
            def preserved(old,new):
                if isinstance(old,dict):return isinstance(new,dict) and all(k in new and preserved(v,new[k]) for k,v in old.items())
                if isinstance(old,list):return isinstance(new,list) and len(old)==len(new) and all(preserved(a,b) for a,b in zip(old,new))
                return old==new
            if not preserved(json.loads(value),json.loads(actual)):raise AssertionError('User state changed: '+name)
        elif actual!=value:raise AssertionError('Download changed: '+name)


def wait_restart(install, version, old_pid):
    event=until(lambda:next((e for e in events(install) if e.get('pid')!=old_pid and e.get('currentVersion')==version and e.get('phase')=='current'),None))
    return event['pid']


def invoke_rendered_install(pid, install):
    profile=legacy.read_json(install/'update-e2e.json')
    if profile.get('isolatedTest') is not True or Path(profile['installDirectory']).resolve()!=install.resolve():
        raise ValueError('Refusing an input event outside the isolated profile')
    button=until(lambda:legacy.read_json(install/'update-e2e-button.json'),timeout=35)
    if button.get('pid')!=pid or button.get('label')!='Install and restart' or not button.get('renderedDialog'):
        raise ValueError('No rendered integration install button')
    user=ctypes.WinDLL('user32',use_last_error=True);kernel=ctypes.WinDLL('kernel32',use_last_error=True)
    kernel.OpenProcess.argtypes=[wintypes.DWORD,wintypes.BOOL,wintypes.DWORD];kernel.OpenProcess.restype=wintypes.HANDLE
    kernel.QueryFullProcessImageNameW.argtypes=[wintypes.HANDLE,wintypes.DWORD,wintypes.LPWSTR,ctypes.POINTER(wintypes.DWORD)]
    kernel.CloseHandle.argtypes=[wintypes.HANDLE]
    handle=kernel.OpenProcess(0x1000,False,pid)
    if not handle:raise RuntimeError('Integration process no longer exists')
    try:
        text=ctypes.create_unicode_buffer(32768);length=wintypes.DWORD(len(text))
        if not kernel.QueryFullProcessImageNameW(handle,0,text,ctypes.byref(length)) or Path(text.value).resolve()!=(install/'remote_send.exe').resolve():
            raise ValueError('Input target process image does not match')
    finally:kernel.CloseHandle(handle)
    callback=ctypes.WINFUNCTYPE(wintypes.BOOL,wintypes.HWND,wintypes.LPARAM)
    user.GetWindowThreadProcessId.argtypes=[wintypes.HWND,ctypes.POINTER(wintypes.DWORD)]
    user.GetClassNameW.argtypes=[wintypes.HWND,wintypes.LPWSTR,ctypes.c_int]
    roots=[];views=[]
    def top(hwnd,_):
        owner=wintypes.DWORD();user.GetWindowThreadProcessId(hwnd,ctypes.byref(owner))
        cls=ctypes.create_unicode_buffer(128);user.GetClassNameW(hwnd,cls,len(cls))
        if owner.value==pid and cls.value=='FLUTTER_RUNNER_WIN32_WINDOW':roots.append(hwnd)
        return True
    user.EnumWindows.argtypes=[callback,wintypes.LPARAM];user.EnumWindows(callback(top),0)
    if len(roots)!=1:raise RuntimeError('No unique integration window')
    def child(hwnd,_):
        cls=ctypes.create_unicode_buffer(128);user.GetClassNameW(hwnd,cls,len(cls))
        if cls.value=='FLUTTERVIEW':views.append(hwnd)
        return True
    user.EnumChildWindows.argtypes=[wintypes.HWND,callback,wintypes.LPARAM];user.EnumChildWindows(roots[0],callback(child),0)
    if len(views)!=1:raise RuntimeError('No unique Flutter input surface')
    x=round(button['x']*button['dpr']);y=round(button['y']*button['dpr'])
    user.SetThreadDpiAwarenessContext.argtypes=[wintypes.HANDLE];user.SetThreadDpiAwarenessContext.restype=wintypes.HANDLE
    previous=user.SetThreadDpiAwarenessContext(ctypes.c_void_p(-4))
    try:
        bounds=wintypes.RECT();user.GetClientRect.argtypes=[wintypes.HWND,ctypes.POINTER(wintypes.RECT)];user.GetClientRect(views[0],ctypes.byref(bounds))
        if not (0<x<bounds.right and 0<y<bounds.bottom):raise ValueError('Rendered button lies outside its own Flutter view')
        user.PostMessageW.argtypes=[wintypes.HWND,wintypes.UINT,wintypes.WPARAM,wintypes.LPARAM];user.PostMessageW.restype=wintypes.BOOL
        point=(y<<16)|(x&0xffff)
        for message,buttons in [(0x200,0),(0x201,1),(0x202,0)]:
            if not user.PostMessageW(views[0],message,buttons,point):raise OSError('Could not post integration pointer event')
            time.sleep(.05)
    finally:user.SetThreadDpiAwarenessContext(previous)
    return dict(method='Flutter HWND pointer events',pid=pid,x=x,y=y)


def close_normally(pid, install):
    # Real WM_CLOSE plus an observed exit code, not TerminateProcess(0).
    k=ctypes.WinDLL('kernel32',use_last_error=True)
    k.OpenProcess.argtypes=[wintypes.DWORD,wintypes.BOOL,wintypes.DWORD];k.OpenProcess.restype=wintypes.HANDLE
    k.QueryFullProcessImageNameW.argtypes=[wintypes.HANDLE,wintypes.DWORD,wintypes.LPWSTR,ctypes.POINTER(wintypes.DWORD)]
    k.WaitForSingleObject.argtypes=[wintypes.HANDLE,wintypes.DWORD];k.GetExitCodeProcess.argtypes=[wintypes.HANDLE,ctypes.POINTER(wintypes.DWORD)]
    k.CloseHandle.argtypes=[wintypes.HANDLE]
    handle=k.OpenProcess(0x1000|0x100000,False,pid)
    if not handle:raise RuntimeError('Cannot observe isolated process exit')
    try:
        path=ctypes.create_unicode_buffer(32768);length=wintypes.DWORD(len(path))
        if not k.QueryFullProcessImageNameW(handle,0,path,ctypes.byref(length)) or Path(path.value).resolve()!=(install/'remote_send.exe').resolve():raise ValueError('Not the isolated test process')
        legacy.post_normal_close(pid)
        if k.WaitForSingleObject(handle,30000)!=0:raise TimeoutError('Normal close did not finish')
        code=wintypes.DWORD()
        if not k.GetExitCodeProcess(handle,ctypes.byref(code)) or code.value!=0:raise AssertionError('Normal shutdown failed: '+hex(code.value))
    finally:k.CloseHandle(handle)


def local_runtime_modules(pid,install):
    import psutil
    required={'msvcp140.dll','vcruntime140.dll','vcruntime140_1.dll'}
    loaded={Path(m.path).name.lower():Path(m.path).resolve() for m in psutil.Process(pid).memory_maps() if Path(m.path).name.lower() in required}
    if set(loaded)!=required or any(path!=(install/name).resolve() for name,path in loaded.items()):raise AssertionError('The fresh app depends on a global developer-machine VC runtime')
    return {name:str(path) for name,path in loaded.items()}


def close_test_process(pid, install):
    # Exact known PID/path identity, never a wildcard or the user's real app.
    kernel=ctypes.WinDLL('kernel32',use_last_error=True)
    kernel.OpenProcess.argtypes=[wintypes.DWORD,wintypes.BOOL,wintypes.DWORD];kernel.OpenProcess.restype=wintypes.HANDLE
    kernel.QueryFullProcessImageNameW.argtypes=[wintypes.HANDLE,wintypes.DWORD,wintypes.LPWSTR,ctypes.POINTER(wintypes.DWORD)]
    kernel.TerminateProcess.argtypes=[wintypes.HANDLE,wintypes.UINT];kernel.CloseHandle.argtypes=[wintypes.HANDLE]
    handle=kernel.OpenProcess(0x1000|1,False,pid)
    if not handle:return
    try:
        buffer=ctypes.create_unicode_buffer(32768);size=wintypes.DWORD(len(buffer))
        if kernel.QueryFullProcessImageNameW(handle,0,buffer,ctypes.byref(size)) and Path(buffer.value).resolve()==(install/'remote_send.exe').resolve():
            kernel.TerminateProcess(handle,0)
    finally:kernel.CloseHandle(handle)


def error_events(pids, since):
    ps=Path(os.environ['SystemRoot'])/'System32/WindowsPowerShell/v1.0/powershell.exe'
    # Only structured metadata for the processes created by this harness.
    script="$pids=@("+','.join(map(str,pids))+ ");$out=@();Get-WinEvent -FilterHashtable @{LogName='Application';Id=1000;StartTime=[DateTime]::Parse('"+since+"')} -ErrorAction SilentlyContinue|ForEach-Object {$d=@{};([xml]$_.ToXml()).Event.EventData.Data|ForEach-Object {$d[$_.Name]=$_.\"#text\"};$raw=$d.ProcessId;if($raw){$n=[Convert]::ToInt32(($raw -replace '^0x',''),16);if($pids -contains $n){$out+=@{pid=$n;app=$d.AppName;code=$d.ExceptionCode;module=$d.ModuleName}}}};ConvertTo-Json -InputObject @($out) -Compress"
    result=subprocess.run([str(ps),'-NoProfile','-NonInteractive','-Command',script],capture_output=True,text=True,timeout=25)
    if result.returncode!=0:raise RuntimeError('Cannot audit Windows Application Error events')
    return json.loads(result.stdout.strip() or '[]')


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--driver-bundle',required=True,type=Path)
    parser.add_argument('--old-package','--old16-package',dest='old_package',required=True,type=Path)
    parser.add_argument('--legacy15-package',required=True,type=Path)
    parser.add_argument('--old-driver-aot',type=Path,help='Previously built isolated old-client AOT, preserving its original shutdown implementation')
    parser.add_argument('--report',required=True,type=Path)
    args=parser.parse_args()
    if os.name!='nt':parser.error('Windows is required')
    bundle=args.driver_bundle.resolve()
    if MARKER not in (bundle/'data/app.so').read_bytes():parser.error('Not an isolated full-UI integration build')
    target_tuple=legacy.file_version(bundle/'remote_send.exe')
    if target_tuple<(1,2,0,18):parser.error('Driver must be a complete release with bundled VC runtime')
    target_version='.'.join(map(str,target_tuple))
    old_aot=args.old_driver_aot or bundle/'data/app.so'
    if MARKER not in old_aot.read_bytes():parser.error('Old client must also use an isolated test AOT')
    run='full-ui-'+uuid.uuid4().hex
    parent=Path(os.environ['LOCALAPPDATA'])/'RemoteSend/E2E';parent.mkdir(parents=True,exist_ok=True)
    work=parent/run;work.mkdir()
    package=work/'remote_send.zip';package_driver(bundle,package)
    key=Ed25519PrivateKey.generate();public=base64.b64encode(key.public_key().public_bytes(Encoding.Raw,PublicFormat.Raw)).decode()
    manifest=dict(schemaVersion=1,appId='remotesend',platform='windows',version=target_version,url='remote_send.zip',sha256=digest(package),size=package.stat().st_size,notes='Isolated full UI update verification')
    manifest['signature']=base64.b64encode(key.sign(publisher.signature_message(manifest['version'],manifest['sha256'],manifest['size'],manifest['notes']))).decode()
    manifest_file=work/'app-update.json';manifest_file.write_text(json.dumps(manifest),encoding='utf-8')
    server=Path('/opt/meshcentral/meshcentral-web/public/updates/remotesend/e2e')/run
    remote=str(server).replace('\\','/')+'/updates/remotesend'
    url='https://172.16.100.250:8443/updates/remotesend/e2e/'+run+'/updates/remotesend/app-update.json'
    subprocess.run(['ssh','-oBatchMode=yes','lizhien',f'mkdir -p {remote}'],check=True,timeout=30)
    subprocess.run(['scp','-oBatchMode=yes',str(package),str(manifest_file),'lizhien:'+remote+'/'],check=True,timeout=120)
    tunnel=_Tunnel(('127.0.0.1',0),_ConnectHandler)
    threading.Thread(target=tunnel.serve_forever,daemon=True).start()
    proxy='PROXY 127.0.0.1:'+str(tunnel.server_address[1])
    gotify=_GotifyServer(('127.0.0.1',0),_GotifyHandler)
    threading.Thread(target=gotify.serve_forever,daemon=True).start()
    gotify_url='http://127.0.0.1:'+str(gotify.server_address[1])
    created=[];results=[];since=datetime.now().isoformat();kernel=ctypes.WinDLL('kernel32');kernel.SetErrorMode.argtypes=[ctypes.c_uint];kernel.SetErrorMode.restype=ctypes.c_uint
    previous_error_mode=kernel.SetErrorMode(0) # normal WER; no crash masking
    try:
        # Start the same COMPLETE payload with no config, history, credentials,
        # or settings. This is a new install, not an update over a seeded app.
        install=work/'fresh-install';unpack_program(package,install)
        (install/'update-e2e.json').write_text(json.dumps(dict(isolatedTest=True,freshInstall=True,installDirectory=str(install),manifestUrl=url,publicKey=public,proxy=proxy)),encoding='utf-8')
        if (install/'config.json').exists():raise AssertionError('Fresh scenario was preconfigured')
        fresh=start(install);created.append((fresh.pid,install))
        ready(install,fresh,'current')
        first=until(lambda:next((e for e in events(install) if e.get('event')=='fresh-install-ready' and e.get('homeRendered')),None))
        if not first['configCreated'] or first['serverCount']!=0 or first['gotifyEnabled'] or first['localUploadApiEnabled'] or not first['portableMode']:raise AssertionError('Fresh install did not create safe usable defaults')
        runtimes=local_runtime_modules(fresh.pid,install)
        close_normally(fresh.pid,install)
        if fresh.wait(timeout=5)!=0:raise AssertionError('Fresh app shutdown failed')
        results.append(dict(scenario='fresh-install-from-complete-zip',pid=fresh.pid,noPreexistingConfig=True,homeRendered=True,safeDefaultsCreated=True,appLocalRuntimeModules=runtimes,exitCode=0))
        print(json.dumps(results[-1]),flush=True)

        # Authentic released executable/plugins/assets; instrument only the AOT
        # entrypoint to isolate storage while running the complete real UI.
        install=work/'modern-install';unpack_program(args.old_package,install)
        old_version='.'.join(map(str,legacy.file_version(install/'remote_send.exe')))
        if legacy.file_version(install/'remote_send.exe')>=target_tuple:raise ValueError('Source must be older than the target')
        shutil.copy2(old_aot,install/'data/app.so')
        prepare_profile(install,url,public,True,proxy,gotify_url)
        old=start(install);created.append((old.pid,install))
        before_state=ready(install,old,'ready')
        if before_state['currentVersion']!=old_version:raise AssertionError('Old native app version mismatch')
        until(lambda:any(e.get('pid')==old.pid and e.get('event')=='clipboard-state' and e.get('enabled') and e.get('phase') in ('waiting','running') for e in events(install)))
        before=config_snapshot(install)
        clicked=invoke_rendered_install(old.pid,install)
        print('REAL_INSTALL_BUTTON_CLICKED',json.dumps(clicked),flush=True)
        code=old.wait(timeout=40)
        if code!=0:raise AssertionError(f'Full app update old exit was {code & 0xffffffff:#x}, not zero')
        new_pid=wait_restart(install,target_version,old.pid);created.append((new_pid,install))
        local_runtime_modules(new_pid,install)
        until(lambda:any(e.get('pid')==new_pid and e.get('installResult')=='上一次更新已完成' and not e.get('installFailed') for e in events(install)))
        assert_preserved(install,before)
        with zipfile.ZipFile(package) as archive:
            if any(hashlib.sha256(archive.read(n)).hexdigest()!=digest(install/n) for n in archive.namelist()):raise AssertionError('Updated files differ from signed package')
        results.append(dict(scenario=f'real-ui-{old_version}-to-{target_version}',preservesOldClientAot=bool(args.old_driver_aot),oldPid=old.pid,newPid=new_pid,oldExitCode=code,uiButtonInvoked=True,source='HTTPS signed feed',configPreserved=True,windowStatePreserved=True,downloadPreserved=True,clipboardSyncActive=True))
        print(json.dumps(results[-1]),flush=True)
        close_test_process(new_pid,install)

        # The old in-app destroy path is broken, but ordinary WM_CLOSE must
        # genuinely shut down the full v15 app. No TerminateProcess(0) shortcut.
        install=work/'legacy-install';unpack_program(args.legacy15_package,install)
        shutil.copy2(bundle/'data/app.so',install/'data/app.so')
        prepare_profile(install,url,public,False,proxy,gotify_url)
        old=start(install);created.append((old.pid,install))
        if ready(install,old,'available')['currentVersion']!='1.2.0.15':raise AssertionError('Legacy native app is not v15')
        before=config_snapshot(install)
        original_key=legacy.PUBLIC_KEY
        try:
            legacy.PUBLIC_KEY=public # test only; CLI has no trust-key override
            migrated=legacy.repair(package,manifest_file,install,old.pid,confirmed_idle=True,recovery_root=work/'legacy-recovery')
        finally:legacy.PUBLIC_KEY=original_key
        code=old.wait(timeout=10)
        if code!=0 or migrated['previousExitCode']!=0:raise AssertionError('Legacy app did not close normally')
        new_pid=wait_restart(install,target_version,old.pid);created.append((new_pid,install))
        assert_preserved(install,before)
        results.append(dict(scenario='legacy-v15-normal-close-complete-package',normalWindowClose=True,oldPid=old.pid,newPid=new_pid,oldExitCode=code,signedPackageVerified=True,explicitIdleConsent=True,configPreserved=True,windowStatePreserved=True,downloadPreserved=True))
        print(json.dumps(results[-1]),flush=True)
        close_test_process(new_pid,install)

        # Also verify replacing an already-stopped installation with the same
        # complete package. The private harness uses the helper to audit copies.
        install=work/'offline-legacy-install';unpack_program(args.legacy15_package,install)
        shutil.copy2(bundle/'data/app.so',install/'data/app.so')
        prepare_profile(install,url,public,False,proxy,gotify_url)
        before=config_snapshot(install)
        script="import sys,json;from pathlib import Path;import repair_legacy_windows_update as r;r.PUBLIC_KEY=sys.argv[1];print(json.dumps(r.repair(Path(sys.argv[2]),Path(sys.argv[3]),Path(sys.argv[4]),None,confirmed_idle=True,recovery_root=Path(sys.argv[5]))))"
        offline=subprocess.run([sys.executable,'-c',script,public,str(package),str(manifest_file),str(install),str(work/'offline-recovery')],cwd=ROOT/'tools',capture_output=True,text=True,timeout=45)
        if offline.returncode!=0:raise RuntimeError('Offline legacy CLI failed: '+offline.stderr[-1000:])
        handed=json.loads(offline.stdout.strip());status=Path(handed['recoveryDirectory'])/'update-status.json'
        final=until(lambda: (lambda s:s if s.get('status') in ['completed','completed_with_exit_error','failed'] else None)(legacy.read_json(status)))
        if final['status']!='completed' or final.get('previousExitCode')!=0:raise AssertionError('Offline migration did not complete cleanly')
        new_pid=wait_restart(install,target_version,-1);created.append((new_pid,install))
        assert_preserved(install,before)
        results.append(dict(scenario='stopped-legacy-complete-package',newPid=new_pid,toolExitCode=0,sourceWasStopped=True,configPreserved=True,windowStatePreserved=True,downloadPreserved=True))
        print(json.dumps(results[-1]),flush=True)
        faults=error_events([pid for pid,_ in created],since)
        if faults:raise AssertionError('Windows recorded an Application Error for the update test')
        report=dict(status='passed',windowsErrorReportingEnabled=True,applicationErrorEvents=faults,scenarios=results,privateTestDirectory=str(work),transport='real Dart HTTPS through loopback CONNECT; test-only key',storageIsolated=True,clipboardContentsSynthetic=True)
        args.report.parent.mkdir(parents=True,exist_ok=True);args.report.write_text(json.dumps(report,indent=2)+'\n',encoding='utf-8')
        print('FULL_UI_AND_LEGACY_UPDATE_PASSED_NO_WINDOWS_ERRORS',flush=True)
    finally:
        for pid,install in reversed(created):close_test_process(pid,install)
        kernel.SetErrorMode(previous_error_mode)
        tunnel.shutdown();tunnel.server_close()
        gotify.shutdown();gotify.server_close()
        # Delete only this generated run's temporary public test feed.
        cleanup="from pathlib import Path;import shutil;p=Path('"+str(server).replace('\\','/')+"');assert p.parent.name=='e2e' and p.name=='"+run+"';shutil.rmtree(p,ignore_errors=True)"
        subprocess.run(['ssh','-oBatchMode=yes','lizhien','python3 -c '+"'"+cleanup.replace("'","'\\''")+"'"],check=True,timeout=30)


if __name__=='__main__':main()
