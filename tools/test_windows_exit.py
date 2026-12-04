#!/usr/bin/env python3
"""Run the real Flutter Windows shutdown probe in disposable, data-free bundles.

Build first with `flutter build windows --release --target=test/fixtures/windows_exit_probe.dart`
in a separate build directory (never overwrite a user's running installation).
Only use a bundle built from that probe entrypoint: this script requires its
marker file and never launches a production RemoteSend entrypoint on purpose.
By default crash dialogs are suppressed only for this process and its own
children; --report-errors enables normal WER after the fix has been verified.
No system-wide WER settings, user preferences, clipboard contents, or vaults change.
"""
import argparse
import ctypes
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--bundle', required=True, type=Path)
    parser.add_argument('--runs', default=2, type=int)
    parser.add_argument('--baseline', action='store_true', help='record known-bad exits instead of requiring exit code zero')
    parser.add_argument('--report', type=Path)
    parser.add_argument('--report-errors', action='store_true', help='enable normal Windows error reporting (use after the fix is verified)')
    args = parser.parse_args()
    if os.name != 'nt':
        parser.error('Windows is required')
    bundle = args.bundle.resolve()
    if not (bundle/'remote_send.exe').is_file() or not (bundle/'data/app.so').is_file():
        parser.error('bundle must be a complete Windows Release built from the probe entrypoint')
    if b'Isolated Windows shutdown test' not in (bundle/'data/app.so').read_bytes():
        parser.error('bundle does not contain the dedicated shutdown probe; refusing to run a production app')
    if args.runs < 1 or args.runs > 10:
        parser.error('--runs must be between 1 and 10')
    kernel = ctypes.WinDLL('kernel32', use_last_error=True)
    kernel.SetErrorMode.argtypes = [ctypes.c_uint]
    kernel.SetErrorMode.restype = ctypes.c_uint
    previous_mode = kernel.SetErrorMode(0 if args.report_errors else 0x1 | 0x2)
    results = []
    try:
        for mode in ('destroy', 'close'):
            for poll in (False, True):
                for run in range(args.runs):
                    with tempfile.TemporaryDirectory(prefix='remotesend-exit-probe-') as directory:
                        root = Path(directory)
                        # Explicit program-only allowlist. Never copy local config,
                        # window state, Downloads, or any other user data.
                        for source in bundle.iterdir():
                            if source.name == 'data' and source.is_dir():
                                shutil.copytree(source, root/'data')
                            elif source.is_file() and (source.suffix.lower() == '.dll' or source.name == 'native_assets.json'):
                                shutil.copy2(source, root/source.name)
                        exe = root/'remote_send_exit_probe.exe'
                        shutil.copy2(bundle/'remote_send.exe', exe)
                        command = [str(exe), '--'+mode]
                        if poll:
                            command.append('--bridge-poll')
                        with (root/'stdout.log').open('wb') as stdout, (root/'stderr.log').open('wb') as stderr:
                            child = subprocess.Popen(command, cwd=root, stdin=subprocess.DEVNULL,
                                                     stdout=stdout, stderr=stderr)
                            started = time.monotonic()
                            try:
                                code = child.wait(timeout=30)
                            except subprocess.TimeoutExpired:
                                child.terminate()
                                child.wait(timeout=10)
                                raise RuntimeError('Probe did not shut down; only this isolated child was terminated') from None
                        marker = root/'exit-probe.json'
                        if not marker.is_file():
                            raise RuntimeError('No probe marker: refusing to treat an arbitrary app as a tested probe')
                        data = json.loads(marker.read_text(encoding='utf-8'))
                        if data.get('pid') != child.pid or data.get('phase') != 'requesting-exit':
                            raise RuntimeError('Probe failed before requesting shutdown')
                        result = {'mode': mode, 'bridgePoll': poll, 'run': run+1,
                                  'pid': child.pid, 'exitCode': code,
                                  'exitCodeHex': f'0x{code & 0xffffffff:08x}',
                                  'seconds': round(time.monotonic()-started, 2),
                                  'werEnabled': args.report_errors}
                        results.append(result)
                        print(json.dumps(result), flush=True)
                        # Windows may still be finishing error-report handles.
                        time.sleep(.2)
    finally:
        kernel.SetErrorMode(previous_mode)
    if args.report:
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text(json.dumps(results, indent=2)+'\n', encoding='utf-8')
    return 0 if args.baseline or all(item['exitCode'] == 0 for item in results) else 1


if __name__ == '__main__':
    sys.exit(main())
