import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import '../services/windows_update_installer.dart';
import '../services/windows_update_manifest.dart';
import '../services/windows_update_service.dart';
import 'config_provider.dart';
import 'download_state_provider.dart';
import 'upload_queue_provider.dart';

enum WindowsUpdatePhase {
  idle,
  checking,
  current,
  available,
  downloading,
  ready,
  installing,
  failed,
}

class WindowsUpdateState {
  const WindowsUpdateState({
    this.phase = WindowsUpdatePhase.idle,
    this.currentVersion = '',
    this.manifest,
    this.lastChecked,
    this.progress = 0,
    this.message = '',
    this.installResult = '',
    this.installFailed = false,
  });

  final WindowsUpdatePhase phase;
  final String currentVersion;
  final WindowsUpdateManifest? manifest;
  final DateTime? lastChecked;
  final double progress;
  final String message;
  final String installResult;
  final bool installFailed;

  WindowsUpdateState copyWith({
    WindowsUpdatePhase? phase,
    String? currentVersion,
    WindowsUpdateManifest? manifest,
    DateTime? lastChecked,
    double? progress,
    String? message,
    String? installResult,
    bool? installFailed,
  }) => WindowsUpdateState(
    phase: phase ?? this.phase,
    currentVersion: currentVersion ?? this.currentVersion,
    manifest: manifest ?? this.manifest,
    lastChecked: lastChecked ?? this.lastChecked,
    progress: progress ?? this.progress,
    message: message ?? this.message,
    installResult: installResult ?? this.installResult,
    installFailed: installFailed ?? this.installFailed,
  );
}

final windowsUpdateServiceProvider = Provider<WindowsUpdateService>(
  (ref) => WindowsUpdateService(),
);
final windowsUpdateInstallerProvider = Provider<WindowsUpdateInstaller>(
  (ref) => const WindowsUpdateInstaller(),
);

final windowsUpdateProvider =
    StateNotifierProvider<WindowsUpdateNotifier, WindowsUpdateState>((ref) {
      return WindowsUpdateNotifier(
        ref,
        ref.read(windowsUpdateServiceProvider),
        ref.read(windowsUpdateInstallerProvider),
      );
    });

class WindowsUpdateNotifier extends StateNotifier<WindowsUpdateState> {
  WindowsUpdateNotifier(this._ref, this._service, this._installer)
    : super(const WindowsUpdateState());

  static const _lastCheckKey = 'windows_update_last_checked';
  final Ref _ref;
  final WindowsUpdateService _service;
  final WindowsUpdateInstaller _installer;
  WindowsUpdateStage? _stage;
  Future<void>? _initializing;
  DateTime? _lastAttempt;
  String? _failedAutomaticPackage;

  Future<void> initialize() => _initializing ??= _load();

  Future<void> _load() async {
    final info = await PackageInfo.fromPlatform();
    final version = WindowsUpdateManifest.currentVersion(
      info.version,
      info.buildNumber,
    );
    DateTime? lastChecked;
    try {
      final prefs = await SharedPreferences.getInstance();
      lastChecked = DateTime.tryParse(prefs.getString(_lastCheckKey) ?? '');
    } catch (_) {}
    if (!mounted) return;
    state = state.copyWith(currentVersion: version, lastChecked: lastChecked);
    try {
      final root = await _service.cacheDirectory();
      final status = File(p.join(root.path, 'update-status.json'));
      if (await status.exists() && !await _readInstallStatus(status, version)) {
        // The new (or rolled-back) process can start before the helper's
        // four-second health check finishes. Keep polling transient results;
        // never delete them before the helper has written the final status.
        unawaited(_waitForInstallResult(status, version));
      }
    } catch (_) {
      // A missing or unreadable result must not block the application.
    }
  }

  Future<bool> _readInstallStatus(File status, String installedVersion) async {
    try {
      if (!await status.exists()) return false;
      final decoded = jsonDecode(await status.readAsString());
      if (!mounted || decoded is! Map) return false;
      final reported = decoded['version'];
      if (reported is! String) return false;
      WindowsUpdateManifest.versionSegments(reported);
      if (decoded['status'] == 'failed') {
        state = state.copyWith(
          installResult: (decoded['message'] ?? '更新安装失败').toString(),
          installFailed: true,
        );
      } else if (decoded['status'] == 'cancelled') {
        state = state.copyWith(
          installResult: (decoded['message'] ?? '已取消更新，未修改程序').toString(),
          installFailed: false,
        );
      } else if ((decoded['status'] == 'completed' ||
              decoded['status'] == 'completed_with_exit_error') &&
          WindowsUpdateManifest.compareVersions(reported, installedVersion) <=
              0) {
        final exitCode = decoded['previousExitCode'];
        final abnormal =
            decoded['status'] == 'completed_with_exit_error' ||
            (exitCode is int && exitCode != 0);
        state = state.copyWith(
          installResult: abnormal
              ? '新版已安装，但旧进程未正常退出（退出码：${exitCode ?? '未知'}）。请保留更新诊断日志。'
              : '上一次更新已完成',
          installFailed: abnormal,
        );
      } else {
        return false;
      }
      await status.delete();
      return true;
    } catch (_) {
      // The helper might be replacing this small JSON file right now.
      return false;
    }
  }

  Future<void> _waitForInstallResult(File status, String version) async {
    for (var attempt = 0; attempt < 30 && mounted; attempt++) {
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted || await _readInstallStatus(status, version)) return;
    }
  }

  Future<void> check({bool manual = false}) async {
    if (state.phase == WindowsUpdatePhase.checking ||
        state.phase == WindowsUpdatePhase.downloading ||
        state.phase == WindowsUpdatePhase.installing) {
      return;
    }
    if (!manual && state.phase == WindowsUpdatePhase.ready) return;
    if (!manual &&
        _lastAttempt != null &&
        DateTime.now().difference(_lastAttempt!) <
            const Duration(seconds: 20)) {
      return;
    }
    _lastAttempt = DateTime.now();
    try {
      await initialize();
      if (!mounted) return;
      final previous = state;
      state = state.copyWith(phase: WindowsUpdatePhase.checking, message: '');
      final source = _ref
          .read(configProvider)
          .valueOrNull
          ?.windowsUpdateManifestUrl;
      final manifest = await _service.check(manifestUrl: source);
      if (!mounted) return;
      final now = DateTime.now();
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_lastCheckKey, now.toIso8601String());
      } catch (_) {}
      if (!mounted) return;
      final newer =
          WindowsUpdateManifest.compareVersions(
            manifest.version,
            state.currentVersion,
          ) >
          0;
      if (newer &&
          previous.phase == WindowsUpdatePhase.ready &&
          previous.manifest?.version == manifest.version &&
          previous.manifest?.sha256 == manifest.sha256 &&
          _stage != null &&
          await _stage!.appDirectory.exists()) {
        state = previous.copyWith(lastChecked: now);
        return;
      }
      if (_stage != null) {
        try {
          await _stage!.directory.delete(recursive: true);
        } catch (_) {}
        _stage = null;
      }
      state = WindowsUpdateState(
        phase: newer
            ? WindowsUpdatePhase.available
            : WindowsUpdatePhase.current,
        currentVersion: state.currentVersion,
        manifest: newer ? manifest : null,
        lastChecked: now,
        message: newer ? '发现新版本' : '已是最新版本',
        installResult: state.installResult,
        installFailed: state.installFailed,
      );
      if (newer &&
          _ref.read(configProvider).valueOrNull?.windowsAutoDownloadUpdates !=
              false) {
        final packageId = '${manifest.version}:${manifest.sha256}';
        if (_failedAutomaticPackage == packageId) {
          state = state.copyWith(message: '自动下载失败，请在设置中重试');
        } else {
          await download();
        }
      }
    } catch (error) {
      if (!mounted) return;
      state = state.copyWith(
        phase: WindowsUpdatePhase.failed,
        message: error is WindowsUpdateException
            ? error.message
            : '检查更新失败：${error is FormatException ? error.message : '网络或清单错误'}',
      );
    }
  }

  Future<void> download() async {
    if (state.phase != WindowsUpdatePhase.available || state.manifest == null) {
      return;
    }
    final manifest = state.manifest!;
    try {
      state = state.copyWith(
        phase: WindowsUpdatePhase.downloading,
        progress: 0,
        message: '正在下载更新',
      );
      final zip = await _service.download(
        manifest,
        onBytes: (bytes) {
          if (mounted) state = state.copyWith(progress: bytes / manifest.size);
        },
      );
      _stage = await _installer.prepare(zip, manifest);
      if (!mounted) return;
      _failedAutomaticPackage = null;
      state = state.copyWith(
        phase: WindowsUpdatePhase.ready,
        progress: 1,
        message: '已校验更新包，等待确认安装',
      );
    } catch (error) {
      if (!mounted) return;
      _failedAutomaticPackage = '${manifest.version}:${manifest.sha256}';
      state = state.copyWith(
        phase: WindowsUpdatePhase.available,
        message: error is WindowsUpdateException ? error.message : '下载或准备更新失败',
      );
    }
  }

  Future<bool> install() async {
    if (state.phase != WindowsUpdatePhase.ready ||
        state.manifest == null ||
        _stage == null) {
      return false;
    }
    final upload = _ref.read(uploadQueueProvider);
    final download = _ref.read(downloadStateProvider);
    if (upload.isProcessing ||
        upload.pendingCount > 0 ||
        download.isDownloading ||
        download.pendingCount > 0) {
      state = state.copyWith(message: '请先完成文件传输，再安装更新');
      return false;
    }
    state = state.copyWith(
      phase: WindowsUpdatePhase.installing,
      message: '正在校验更新助手，软件仍在运行',
    );
    try {
      final root = await _service.cacheDirectory();
      await root.create(recursive: true);
      await _installer.launch(
        stage: _stage!,
        manifest: state.manifest!,
        installDirectory: p.dirname(Platform.resolvedExecutable),
        currentPid: pid,
        statusFile: p.join(root.path, 'update-status.json'),
      );
      if (!mounted) return false;
      // A transfer can arrive through the local API while preflight/handoff
      // is in progress. Cancel the waiting helper instead of closing on it.
      final uploadsNow = _ref.read(uploadQueueProvider);
      final downloadsNow = _ref.read(downloadStateProvider);
      if (uploadsNow.isProcessing ||
          uploadsNow.pendingCount > 0 ||
          downloadsNow.isDownloading ||
          downloadsNow.pendingCount > 0) {
        await _installer.cancelLaunch(_stage!);
        state = state.copyWith(
          phase: WindowsUpdatePhase.ready,
          message: '请先完成文件传输，再安装更新',
        );
        return false;
      }
      state = state.copyWith(message: '更新助手已接管，程序即将退出并安装更新');
      // Use the ordinary native window-close path. It destroys the HWND and
      // Flutter controller before leaving the message loop, rather than only
      // posting WM_QUIT through window_manager.destroy().
      await windowManager.close();
      return true;
    } catch (error) {
      try {
        await _installer.cancelLaunch(_stage!);
      } catch (_) {
        /* Retain the launch error. */
      }
      if (!mounted) return false;
      state = state.copyWith(
        phase: WindowsUpdatePhase.failed,
        message: '无法启动更新程序，软件未退出：$error',
      );
      return false;
    }
  }
}
