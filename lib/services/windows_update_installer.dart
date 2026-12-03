import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import 'windows_update_manifest.dart';
import 'windows_update_service.dart';

class WindowsUpdateStage {
  const WindowsUpdateStage(this.directory, this.files);
  final Directory directory;
  final List<String> files;
  Directory get appDirectory => Directory(p.join(directory.path, 'app'));
}

class WindowsUpdateInstaller {
  const WindowsUpdateInstaller({
    this.handoffTimeout = const Duration(seconds: 15),
  });

  final Duration handoffTimeout;

  static const _maxExpandedBytes = 512 * 1024 * 1024;
  static const _maxEntries = 4096;
  static final _unsafeSegment = RegExp(r'[<>:"\\|?*\x00-\x1f\x7f]');
  static final _reservedSegment = RegExp(
    r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)',
    caseSensitive: false,
  );

  static bool allowedProgramPath(String name) {
    if (name.isEmpty ||
        name.startsWith('/') ||
        name.contains('\\') ||
        name.contains('//') ||
        name.endsWith('/') ||
        name.contains(':')) {
      return false;
    }
    final parts = name.split('/');
    if (parts.any(
      (segment) =>
          segment.isEmpty ||
          segment == '.' ||
          segment == '..' ||
          segment.endsWith('.') ||
          segment.endsWith(' ') ||
          _unsafeSegment.hasMatch(segment) ||
          _reservedSegment.hasMatch(segment),
    )) {
      return false;
    }
    if (parts.length == 1) {
      return name == 'remote_send.exe' ||
          name == 'native_assets.json' ||
          name.toLowerCase().endsWith('.dll');
    }
    return parts.first == 'data';
  }

  Future<WindowsUpdateStage> prepare(
    File package,
    WindowsUpdateManifest manifest, {
    Directory? tempRoot,
  }) async {
    if (!await package.exists() ||
        await package.length() != manifest.size ||
        (await sha256.bind(package.openRead()).first).toString() !=
            manifest.sha256) {
      throw const WindowsUpdateException('更新包大小或 SHA-256 校验失败');
    }
    final root = tempRoot ?? Directory.systemTemp;
    final stage = await root.createTemp('remotesend-update-');
    final input = InputFileStream(package.path);
    try {
      final archive = ZipDecoder().decodeStream(input);
      if (archive.length > _maxEntries) {
        throw const WindowsUpdateException('更新包文件数量异常');
      }
      final files = <String>[];
      final seen = <String>{};
      var expanded = 0;
      for (final entry in archive) {
        if (!entry.isFile) continue;
        final name = entry.name;
        expanded += entry.size;
        if (!allowedProgramPath(name) ||
            entry.isSymbolicLink ||
            entry.mode & 0xf000 == 0xa000 ||
            entry.size < 0 ||
            expanded > _maxExpandedBytes ||
            !seen.add(name.toLowerCase())) {
          throw WindowsUpdateException('更新包包含不安全的文件：$name');
        }
        files.add(name);
      }
      if (!seen.containsAll({
        'remote_send.exe',
        'flutter_windows.dll',
        'data/app.so',
        'data/icudtl.dat',
        'data/flutter_assets/assetmanifest.bin',
      })) {
        throw const WindowsUpdateException('更新包缺少 Windows 程序文件');
      }
      for (final entry in archive) {
        if (!entry.isFile) continue;
        final output = File(
          p.joinAll([stage.path, 'app', ...entry.name.split('/')]),
        );
        await output.parent.create(recursive: true);
        final bytes = entry.readBytes();
        if (bytes == null || bytes.length != entry.size) {
          throw const WindowsUpdateException('更新包解压失败');
        }
        await output.writeAsBytes(bytes, flush: true);
        entry.clear();
      }
      await File(
        p.join(stage.path, 'files.json'),
      ).writeAsString(jsonEncode(files), flush: true);
      return WindowsUpdateStage(stage, files);
    } catch (_) {
      await stage.delete(recursive: true);
      rethrow;
    } finally {
      await input.close();
    }
  }

  /// Fail before closing the app if the directory cannot accept new files.
  /// The helper still handles races or locks on individual program files.
  Future<void> ensureWritableInstallDirectory(
    String path,
    int processId,
  ) async {
    final directory = Directory(path);
    if (!await directory.exists()) {
      throw const WindowsUpdateException('安装目录不存在，请手动更新');
    }
    final probe = File(
      p.join(
        path,
        '.remotesend-update-write-$processId-${DateTime.now().microsecondsSinceEpoch}',
      ),
    );
    var created = false;
    try {
      await probe.create(exclusive: true);
      created = true;
    } catch (_) {
      throw const WindowsUpdateException('安装目录不可写，请手动更新');
    } finally {
      if (created) {
        try {
          await probe.delete();
        } catch (_) {}
      }
    }
  }

  /// Return only after the real, detached helper has validated the stage and
  /// acknowledged this launch. The caller MUST keep the app alive on failure.
  Future<void> launch({
    required WindowsUpdateStage stage,
    required WindowsUpdateManifest manifest,
    required String installDirectory,
    required int currentPid,
    required String statusFile,
  }) async {
    if (!Platform.isWindows) {
      throw UnsupportedError('Windows updater is Windows-only');
    }
    final installerPath = p.normalize(p.absolute(installDirectory));
    if (p.equals(installerPath, stage.directory.path) ||
        !stage.files.contains('remote_send.exe')) {
      throw const WindowsUpdateException('更新目录无效');
    }
    await ensureWritableInstallDirectory(installerPath, currentPid);
    final script = await rootBundle.loadString(
      'assets/windows_update_helper.ps1',
    );
    final scriptFile = File(p.join(stage.directory.path, 'apply-update.ps1'));
    // rootBundle's UTF-8 decoder removes the source BOM. Windows PowerShell
    // 5.1 otherwise reads Chinese strings as ANSI and can fail before try/catch.
    await scriptFile.writeAsBytes([
      0xef,
      0xbb,
      0xbf,
      ...utf8.encode(script.replaceFirst(RegExp(r'^\uFEFF'), '')),
    ], flush: true);
    final cancellation = File(p.join(stage.directory.path, 'cancel-update'));
    if (await cancellation.exists()) await cancellation.delete();
    final token = const Uuid().v4();
    final preflight = File(
      p.join(stage.directory.path, 'preflight-status.json'),
    );
    final handoff = File(p.join(stage.directory.path, 'handoff-$token.json'));
    final args = [
      '-NoProfile',
      '-NonInteractive',
      '-ExecutionPolicy',
      'Bypass',
      '-WindowStyle',
      'Hidden',
      '-File',
      scriptFile.path,
      '-InstallDir',
      installerPath,
      '-StageDir',
      stage.directory.path,
      '-Version',
      manifest.version,
      '-ProcessIdToWait',
      '$currentPid',
      '-LaunchToken',
      token,
    ];
    int? helperPid;
    try {
      // Execute the exact file we wrote, not the BOM-bearing source asset.
      final validation = await Process.run('powershell.exe', [
        ...args,
        '-StatusFile',
        preflight.path,
        '-ValidateOnly',
      ]).timeout(handoffTimeout);
      final validated = await _launchStatus(preflight);
      if (validation.exitCode != 0 ||
          validated?['status'] != 'validated' ||
          validated?['launchToken'] != token ||
          validated?['version'] != manifest.version) {
        await _writeLaunchDiagnostic(
          stage,
          '${validation.stdout}\n${validation.stderr}',
        );
        throw const WindowsUpdateException(
          '更新助手校验失败，软件未退出；请查看暂存目录中的 launch-error.log',
        );
      }
      helperPid = await _spawnHelper(stage, {
        'InstallDir': installerPath,
        'StageDir': stage.directory.path,
        'Version': manifest.version,
        'ProcessIdToWait': '$currentPid',
        'LaunchToken': token,
        'StatusFile': statusFile,
        'HandoffFile': handoff.path,
      });
      final deadline = DateTime.now().add(handoffTimeout);
      while (DateTime.now().isBefore(deadline)) {
        final status = await _launchStatus(handoff);
        if (status?['launchToken'] == token &&
            status?['version'] == manifest.version &&
            status?['helperPid'] == helperPid) {
          if (status?['status'] == 'waiting') return;
          if (status?['status'] == 'failed' ||
              status?['status'] == 'cancelled') {
            throw WindowsUpdateException(
              '更新助手未能接管，软件未退出：${status?['message']}',
            );
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      await _writeLaunchDiagnostic(
        stage,
        'handoff-timeout expected-helper=$helperPid status=${await _launchStatus(handoff)}',
      );
      throw const WindowsUpdateException(
        '更新助手未确认接管，软件未退出；请检查 PowerShell 或安全软件限制',
      );
    } catch (error) {
      try {
        await cancelLaunch(stage);
      } catch (_) {
        /* Still kill our helper. */
      }
      // This helper belongs to this attempt; our app has not exited, so it
      // cannot yet be applying files. Do not leave a hidden pending installer.
      if (helperPid != null) Process.killPid(helperPid);
      await _writeLaunchDiagnostic(stage, '$error');
      if (error is WindowsUpdateException) rethrow;
      throw const WindowsUpdateException(
        '无法启动或校验更新助手，软件未退出；请查看 launch-error.log',
      );
    }
  }

  static String _psLiteral(String text) => "'${text.replaceAll("'", "''")}'";

  Future<int> _spawnHelper(
    WindowsUpdateStage stage,
    Map<String, String> parameters,
  ) async {
    // On Windows PowerShell 5.1 a process created with DETACHED_PROCESS can
    // exit before executing any script (no valid console handles). A normal,
    // short-lived bootstrap creates an independent hidden console. Keep child
    // arguments in a private UTF-8 request file instead of nesting long encoded
    // commands. Only two quoted file paths cross the Windows command line.
    final request = File(p.join(stage.directory.path, 'launch-request.json'));
    await request.writeAsString(jsonEncode(parameters), flush: true);
    final entry = File(p.join(stage.directory.path, 'start-update.ps1'));
    const wrapper = r'''
param([Parameter(Mandatory=$true)][string]$RequestFile)
$ErrorActionPreference = 'Stop'
$request = [IO.File]::ReadAllText($RequestFile, [Text.Encoding]::UTF8) | ConvertFrom-Json
$parameters = @{}
foreach ($key in @('InstallDir','StageDir','Version','ProcessIdToWait','LaunchToken','StatusFile','HandoffFile')) {
  $parameters[$key] = $request.$key
}
& (Join-Path $PSScriptRoot 'apply-update.ps1') @parameters
''';
    await entry.writeAsBytes([
      0xef,
      0xbb,
      0xbf,
      ...utf8.encode(wrapper),
    ], flush: true);
    final powershell = p.join(
      Platform.environment['SystemRoot'] ?? r'C:\Windows',
      'System32',
      'WindowsPowerShell',
      'v1.0',
      'powershell.exe',
    );
    final bootstrap =
        '\$child = Start-Process -FilePath ${_psLiteral(powershell)} '
        '-ArgumentList @(${['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', '"${entry.path}"', '-RequestFile', '"${request.path}"'].map(_psLiteral).join(',')}) '
        '-WindowStyle Hidden -PassThru; '
        '[Console]::Out.WriteLine(\$child.Id)';
    final bootstrapFile = File(
      p.join(stage.directory.path, 'spawn-update.ps1'),
    );
    await bootstrapFile.writeAsBytes([
      0xef,
      0xbb,
      0xbf,
      ...utf8.encode(bootstrap),
    ], flush: true);
    final process = await Process.start(powershell, [
      '-NoProfile',
      '-NonInteractive',
      '-ExecutionPolicy',
      'Bypass',
      '-WindowStyle',
      'Hidden',
      '-File',
      bootstrapFile.path,
    ]);
    final errors = StringBuffer();
    final errorSubscription = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .listen((text) {
          if (errors.length < 16384) errors.write(text);
        });
    try {
      await process.stdin.close();
      // Do not await stdout EOF: a ShellExecute descendant may inherit an
      // unused pipe handle even after the bootstrap itself has exited.
      final line = await process.stdout
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .first
          .timeout(handoffTimeout);
      final helperPid = int.tryParse(line.trim());
      if (helperPid == null || helperPid <= 0) {
        throw const WindowsUpdateException('更新助手启动引导失败，软件未退出');
      }
      return helperPid;
    } catch (_) {
      process.kill();
      await _writeLaunchDiagnostic(stage, errors.toString());
      rethrow;
    } finally {
      await errorSubscription.cancel();
    }
  }

  static Future<Map<String, dynamic>?> _launchStatus(File file) async {
    try {
      final json = jsonDecode(await file.readAsString());
      return json is Map<String, dynamic> ? json : null;
    } catch (_) {
      return null; // The helper may still be atomically publishing this file.
    }
  }

  static Future<void> _writeLaunchDiagnostic(
    WindowsUpdateStage stage,
    String message,
  ) async {
    try {
      await File(
        p.join(stage.directory.path, 'launch-error.log'),
      ).writeAsString(
        '${DateTime.now().toIso8601String()} $message\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {
      /* Do not hide the original launch failure. */
    }
  }

  Future<void> cancelLaunch(WindowsUpdateStage stage) async {
    if (!await stage.directory.exists()) return;
    await File(
      p.join(stage.directory.path, 'cancel-update'),
    ).writeAsString('cancel', flush: true);
  }
}
