import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'windows_update_manifest.dart';
import 'windows_update_service.dart';

class WindowsUpdateStage {
  const WindowsUpdateStage(this.directory, this.files);
  final Directory directory;
  final List<String> files;
  Directory get appDirectory => Directory(p.join(directory.path, 'app'));
}

class WindowsUpdateInstaller {
  const WindowsUpdateInstaller();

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

  /// Spawn an updater outside the running app. The caller must then ask the
  /// user to close this app; the helper waits for the process to exit before
  /// touching any DLL or the executable. No user data is in [stage.files].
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
    final script = await rootBundle.loadString(
      'assets/windows_update_helper.ps1',
    );
    final scriptFile = File(p.join(stage.directory.path, 'apply-update.ps1'));
    await scriptFile.writeAsString(script, flush: true);
    final installerPath = p.normalize(p.absolute(installDirectory));
    if (p.equals(installerPath, stage.directory.path) ||
        !stage.files.contains('remote_send.exe')) {
      throw const WindowsUpdateException('更新目录无效');
    }
    await ensureWritableInstallDirectory(installerPath, currentPid);
    await Process.start('powershell.exe', [
      '-NoProfile',
      '-NonInteractive',
      '-ExecutionPolicy',
      'Bypass',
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
      '-StatusFile',
      statusFile,
    ], mode: ProcessStartMode.detached);
  }
}
