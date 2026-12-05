import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:remote_send/services/windows_update_installer.dart';
import 'package:remote_send/services/windows_update_manifest.dart';
import 'package:remote_send/services/windows_update_service.dart';

// Real Windows processes, never the user's RemoteSend installation or vault.
// The tiny managed probes only write a PID marker inside this test's directory.
const _probeSource = r'''
using System;
using System.IO;
using System.Reflection;
using System.Diagnostics;
[assembly: AssemblyFileVersion("1.2.0+@VERSION@")]
class Probe {
  static void Main() {
    string dir = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
    FileStream held = null;
    string lockRequest = Path.Combine(dir, "cleanup-lock-path.txt");
    if ("@VERSION@" == "14" && File.Exists(lockRequest)) {
      held = new FileStream(File.ReadAllText(lockRequest), FileMode.Open, FileAccess.Read, FileShare.Read);
    }
    File.WriteAllText(Path.Combine(dir, "probe-started.json"),
      "{\"pid\":" + Process.GetCurrentProcess().Id + ",\"version\":\"@VERSION@\"}");
    if ("@VERSION@" == "14" && File.Exists(Path.Combine(dir, "probe-exit-immediately.flag"))) return;
    System.Threading.Thread.Sleep(60000);
    if (held != null) held.Dispose();
  }
}
''';

Future<Map<String, dynamic>?> _json(File file) async {
  try {
    return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
  } catch (_) {
    return null;
  }
}

Future<void> _until(Future<bool> Function() predicate) async {
  final watch = Stopwatch()..start();
  while (watch.elapsed < const Duration(seconds: 30)) {
    if (await predicate()) return;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  fail('Timed out waiting for isolated Windows helper/probe');
}

Future<String> _digest(File file) async =>
    (await sha256.bind(file.openRead()).first).toString();

class _Fixture {
  _Fixture(this.root, this.original, this.replacement);
  final Directory root;
  final File original, replacement;
  Process? parent;
  int? helperPid;
  Directory get install => Directory(p.join(root.path, '安装 目录'));
  Directory get stageDir => Directory(p.join(root.path, '更新 暂存'));
  File get status => File(p.join(root.path, 'state', 'update-status.json'));
  File get log => File(p.join(root.path, 'state', 'update-status.log'));
  File get marker => File(p.join(install.path, 'probe-started.json'));
  File get installedExe => File(p.join(install.path, 'remote_send.exe'));
  File get config => File(p.join(install.path, 'config.json'));
  WindowsUpdateStage get stage =>
      WindowsUpdateStage(stageDir, ['remote_send.exe', 'probe.dll']);
  WindowsUpdateManifest get manifest => WindowsUpdateManifest(
    version: '1.2.0.14',
    uri: Uri.parse('https://example.org/updates/remotesend/remote_send.zip'),
    sha256: 'a' * 64,
    size: 1,
    notes: 'isolated helper test',
  );

  Future<void> prepare() async {
    await install.create(recursive: true);
    await Directory(p.join(stageDir.path, 'app')).create(recursive: true);
    await original.copy(installedExe.path);
    await replacement.copy(p.join(stageDir.path, 'app', 'remote_send.exe'));
    await File(p.join(install.path, 'probe.dll')).writeAsBytes([1]);
    await File(p.join(stageDir.path, 'app', 'probe.dll')).writeAsBytes([2]);
    await File(
      p.join(stageDir.path, 'files.json'),
    ).writeAsString(jsonEncode(stage.files));
    await config.writeAsString('{"sentinel":"原配置"}');
    await File(p.join(install.path, 'personal.txt')).writeAsString('untouched');
  }

  Future<void> launch({bool fakeParent = true}) async {
    if (fakeParent) {
      parent = await Process.start('powershell.exe', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        "while (-not [IO.File]::Exists('${p.join(root.path, 'parent-exit').replaceAll("'", "''")}')) { Start-Sleep -Milliseconds 50 }; exit 0",
      ]);
    }
    try {
      await const WindowsUpdateInstaller().launch(
        stage: stage,
        manifest: manifest,
        installDirectory: install.path,
        currentPid: parent?.pid ?? pid,
        statusFile: status.path,
      );
    } catch (_) {
      for (final file in [
        status,
        log,
        File(p.join(stageDir.path, 'launch-error.log')),
      ]) {
        if (await file.exists()) {
          // These isolated logs contain only probe paths and launch markers.
          printOnFailure(
            '${p.basename(file.path)}: ${await file.readAsString()}',
          );
        }
      }
      rethrow;
    }
    helperPid = (await _json(status))?['helperPid'] as int?;
  }

  Future<void> waitStatus(String expected) async => _until(() async {
    final value = await _json(status);
    if (expected != 'failed' && value?['status'] == 'failed') {
      if (await log.exists()) printOnFailure(await log.readAsString());
      fail('Isolated helper failed: ${value?['message']}');
    }
    return value?['status'] == expected;
  });

  Future<void> stopParent({bool abnormal = false}) async {
    if (abnormal) {
      parent!.kill();
    } else {
      await File(p.join(root.path, 'parent-exit')).writeAsString('exit');
    }
    final code = await parent!.exitCode;
    if (!abnormal) expect(code, 0);
  }

  Future<void> assertUserFiles() async {
    expect(await config.readAsString(), '{"sentinel":"原配置"}');
    expect(
      await File(p.join(install.path, 'personal.txt')).readAsString(),
      'untouched',
    );
  }

  Future<void> close() async {
    if (await stageDir.exists()) {
      await const WindowsUpdateInstaller().cancelLaunch(stage);
    }
    final helper = await _json(status);
    if (helperPid != null &&
        ['waiting', 'installing'].contains(helper?['status'])) {
      Process.killPid(helperPid!);
    }
    parent?.kill();
    if (parent != null) await parent!.exitCode;
    final app = await _json(marker);
    if (app?['pid'] is int) Process.killPid(app!['pid'] as int);
    await _until(() async {
      try {
        await root.delete(recursive: true);
        return true;
      } on FileSystemException {
        return false;
      }
    });
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('real detached Windows update handoff', () {
    late Directory probes;
    late File oldExe, newExe;
    late _Fixture fixture;
    setUpAll(() async {
      probes = await Directory.systemTemp.createTemp('update-helper-probes-');
      final compiler = p.join(
        Platform.environment['WINDIR']!,
        'Microsoft.NET',
        'Framework64',
        'v4.0.30319',
        'csc.exe',
      );
      for (final version in ['10', '14']) {
        final source = File(p.join(probes.path, 'Probe$version.cs'));
        await source.writeAsString(
          _probeSource.replaceAll('@VERSION@', version),
        );
        final exe = File(p.join(probes.path, 'probe$version.exe'));
        final result = await Process.run(compiler, [
          '/nologo',
          '/target:winexe',
          '/out:${exe.path}',
          source.path,
        ]);
        expect(
          result.exitCode,
          0,
          reason: '${result.stdout}\n${result.stderr}',
        );
        if (version == '10') {
          oldExe = exe;
        } else {
          newExe = exe;
        }
      }
    });
    tearDownAll(() async {
      await probes.delete(recursive: true);
    });
    setUp(() async {
      fixture = _Fixture(
        await Directory.systemTemp.createTemp("更新 helper 空格 ' &-"),
        oldExe,
        newExe,
      );
      await fixture.prepare();
    });
    tearDown(() async {
      await fixture.close();
    });

    test(
      'written BOM script acknowledges before exit, then updates and restarts',
      () async {
        await fixture.launch();
        final bytes = await File(
          p.join(fixture.stageDir.path, 'apply-update.ps1'),
        ).readAsBytes();
        expect(bytes.take(3), [0xef, 0xbb, 0xbf]);
        final waiting = await _json(fixture.status);
        expect(waiting?['status'], 'waiting');
        expect(waiting?['version'], '1.2.0.14');
        expect(waiting?['launchToken'], matches(RegExp(r'^[a-f0-9-]{36}$')));
        expect(waiting?['helperPid'], isA<int>());
        expect(await _digest(fixture.installedExe), await _digest(oldExe));
        expect(await fixture.marker.exists(), isFalse);
        await fixture.stopParent();
        await fixture.waitStatus('completed');
        expect((await _json(fixture.status))?['previousExitCode'], 0);
        expect(await _digest(fixture.installedExe), await _digest(newExe));
        expect((await _json(fixture.marker))?['version'], '14');
        await fixture.assertUserFiles();
        expect(await fixture.log.readAsString(), contains('completed:'));
      },
    );

    test(
      'an unobservable parent refuses update before changing program files',
      () async {
        await expectLater(
          const WindowsUpdateInstaller().launch(
            stage: fixture.stage,
            manifest: fixture.manifest,
            installDirectory: fixture.install.path,
            currentPid: 2147483647,
            statusFile: fixture.status.path,
          ),
          throwsA(isA<WindowsUpdateException>()),
        );
        expect(await _digest(fixture.installedExe), await _digest(oldExe));
        expect(await fixture.marker.exists(), isFalse);
        await fixture.assertUserFiles();
      },
    );

    test('an abnormal old exit is not reported as a clean update', () async {
      await fixture.launch();
      await fixture.stopParent(abnormal: true);
      await fixture.waitStatus('completed_with_exit_error');
      expect((await _json(fixture.status))?['previousExitCode'], isNot(0));
      expect(await _digest(fixture.installedExe), await _digest(newExe));
      await fixture.assertUserFiles();
    });

    test(
      'preflight failure refuses handoff even with a stale waiting status',
      () async {
        await fixture.status.parent.create(recursive: true);
        await fixture.status.writeAsString(
          jsonEncode({
            'status': 'waiting',
            'version': '1.2.0.14',
            'launchToken': 'previous-attempt',
            'helperPid': 1,
          }),
        );
        await File(p.join(fixture.stageDir.path, 'app', 'probe.dll')).delete();
        await expectLater(
          fixture.launch(fakeParent: false),
          throwsA(
            isA<WindowsUpdateException>().having(
              (e) => e.message,
              'message',
              contains('软件未退出'),
            ),
          ),
        );
        expect(await _digest(fixture.installedExe), await _digest(oldExe));
        expect(await fixture.marker.exists(), isFalse);
        expect(
          await File(
            p.join(fixture.stageDir.path, 'launch-error.log'),
          ).exists(),
          isTrue,
        );
        // Do not let teardown treat the deliberate stale PID as our process.
        await fixture.status.delete();
        await fixture.assertUserFiles();
      },
    );

    test(
      'cancelled handoff cannot install when the parent later exits',
      () async {
        await fixture.launch();
        await const WindowsUpdateInstaller().cancelLaunch(fixture.stage);
        await fixture.waitStatus('cancelled');
        await fixture.stopParent();
        await Future<void>.delayed(const Duration(milliseconds: 600));
        expect(await _digest(fixture.installedExe), await _digest(oldExe));
        expect(await fixture.marker.exists(), isFalse);
        await fixture.assertUserFiles();
      },
    );

    test(
      'a new process that exits is rolled back and the old program restarts',
      () async {
        await File(
          p.join(fixture.install.path, 'probe-exit-immediately.flag'),
        ).writeAsString('test');
        await fixture.launch();
        await fixture.stopParent();
        await fixture.waitStatus('failed');
        await _until(
          () async => (await _json(fixture.marker))?['version'] == '10',
        );
        expect(await _digest(fixture.installedExe), await _digest(oldExe));
        expect(
          await File(p.join(fixture.install.path, 'probe.dll')).readAsBytes(),
          [1],
        );
        await fixture.assertUserFiles();
        expect(
          await fixture.log.readAsString(),
          contains('rollback-completed'),
        );
        expect((await _json(fixture.status))?['message'], contains('新版本未能启动'));
      },
    );

    test('a brief status-reader handle does not abort installation', () async {
      await fixture.launch();
      final reader = await fixture.status.open();
      try {
        await fixture.stopParent();
        await _until(
          () async =>
              (await fixture.log.readAsString()).contains('installing:'),
        );
        await Future<void>.delayed(const Duration(milliseconds: 150));
      } finally {
        await reader.close();
      }
      await fixture.waitStatus('completed');
      expect(await _digest(fixture.installedExe), await _digest(newExe));
      await fixture.assertUserFiles();
    });

    test(
      'locked staging cleanup never rolls back a healthy new process',
      () async {
        final held = File(p.join(fixture.stageDir.path, 'hold-open.txt'));
        await held.writeAsString('test lock');
        await File(
          p.join(fixture.install.path, 'cleanup-lock-path.txt'),
        ).writeAsString(held.path);
        await fixture.launch();
        await fixture.stopParent();
        await fixture.waitStatus('completed');
        await _until(
          () async =>
              (await fixture.log.readAsString()).contains('cleanup-warning:'),
        );
        expect(await _digest(fixture.installedExe), await _digest(newExe));
        expect((await _json(fixture.marker))?['version'], '14');
        expect((await _json(fixture.status))?['status'], 'completed');
        await fixture.assertUserFiles();
      },
    );
  }, skip: !Platform.isWindows);
}
