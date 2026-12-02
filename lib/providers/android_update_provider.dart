import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/android_apk_installer_service.dart';
import '../services/android_update_manifest.dart';
import '../services/android_update_service.dart';
import 'config_provider.dart';
import 'download_state_provider.dart';
import 'upload_queue_provider.dart';

enum AndroidUpdatePhase {
  idle,
  checking,
  current,
  available,
  downloading,
  ready,
  installing,
  failed,
}

class AndroidUpdateState {
  const AndroidUpdateState({
    this.phase = AndroidUpdatePhase.idle,
    this.currentVersion = '',
    this.currentVersionCode = 0,
    this.manifest,
    this.lastChecked,
    this.progress = 0,
    this.message = '',
  });

  final AndroidUpdatePhase phase;
  final String currentVersion;
  final int currentVersionCode;
  final AndroidUpdateManifest? manifest;
  final DateTime? lastChecked;
  final double progress;
  final String message;

  AndroidUpdateState copyWith({
    AndroidUpdatePhase? phase,
    String? currentVersion,
    int? currentVersionCode,
    AndroidUpdateManifest? manifest,
    DateTime? lastChecked,
    double? progress,
    String? message,
  }) => AndroidUpdateState(
    phase: phase ?? this.phase,
    currentVersion: currentVersion ?? this.currentVersion,
    currentVersionCode: currentVersionCode ?? this.currentVersionCode,
    manifest: manifest ?? this.manifest,
    lastChecked: lastChecked ?? this.lastChecked,
    progress: progress ?? this.progress,
    message: message ?? this.message,
  );
}

final androidUpdateServiceProvider = Provider<AndroidUpdateService>(
  (ref) => AndroidUpdateService(),
);
final androidUpdateInstallerProvider = Provider<AndroidApkInstallerService>(
  (ref) => const AndroidApkInstallerService(),
);
final androidUpdateProvider =
    StateNotifierProvider<AndroidUpdateNotifier, AndroidUpdateState>((ref) {
      return AndroidUpdateNotifier(
        ref,
        ref.read(androidUpdateServiceProvider),
        ref.read(androidUpdateInstallerProvider),
      );
    });

class AndroidUpdateNotifier extends StateNotifier<AndroidUpdateState> {
  AndroidUpdateNotifier(this._ref, this._service, this._installer)
    : super(const AndroidUpdateState());

  final Ref _ref;
  final AndroidUpdateService _service;
  final AndroidApkInstallerService _installer;
  File? _apk;
  Future<void>? _initializing;
  DateTime? _lastAttempt;
  String? _failedAutomaticPackage;
  static const _lastCheckKey = 'android_update_last_checked';

  Future<void> initialize() => _initializing ??= _load();

  Future<void> _load() async {
    final info = await PackageInfo.fromPlatform();
    final code = int.tryParse(info.buildNumber);
    if (code == null ||
        code <= 0 ||
        !RegExp(r'^\d+\.\d+\.\d+$').hasMatch(info.version)) {
      throw const FormatException('Invalid installed Android version');
    }
    DateTime? checked;
    try {
      final prefs = await SharedPreferences.getInstance();
      checked = DateTime.tryParse(prefs.getString(_lastCheckKey) ?? '');
    } catch (_) {}
    if (mounted) {
      state = state.copyWith(
        currentVersion: '${info.version}.$code',
        currentVersionCode: code,
        lastChecked: checked,
      );
    }
  }

  Future<void> check({bool manual = false}) async {
    if (state.phase == AndroidUpdatePhase.checking ||
        state.phase == AndroidUpdatePhase.downloading ||
        state.phase == AndroidUpdatePhase.installing) {
      return;
    }
    if (!manual && state.phase == AndroidUpdatePhase.ready) return;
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
      state = state.copyWith(phase: AndroidUpdatePhase.checking, message: '');
      final source = _ref
          .read(configProvider)
          .valueOrNull
          ?.androidUpdateManifestUrl;
      final manifest = await _service.check(manifestUrl: source);
      if (!mounted) return;
      final now = DateTime.now();
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_lastCheckKey, now.toIso8601String());
      } catch (_) {}
      if (!mounted) return;
      final newer = manifest.versionCode > state.currentVersionCode;
      if (newer &&
          previous.phase == AndroidUpdatePhase.ready &&
          previous.manifest?.version == manifest.version &&
          previous.manifest?.sha256 == manifest.sha256 &&
          _apk != null &&
          await _service.isValid(_apk!, manifest)) {
        state = previous.copyWith(lastChecked: now);
        return;
      }
      _apk = null;
      state = AndroidUpdateState(
        phase: newer
            ? AndroidUpdatePhase.available
            : AndroidUpdatePhase.current,
        currentVersion: state.currentVersion,
        currentVersionCode: state.currentVersionCode,
        manifest: newer ? manifest : null,
        lastChecked: now,
        message: newer ? '发现 Android 新版本' : '已是最新版本',
      );
      if (newer &&
          _ref.read(configProvider).valueOrNull?.androidAutoDownloadUpdates !=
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
        phase: AndroidUpdatePhase.failed,
        message: error is AndroidUpdateException
            ? error.message
            : '检查 Android 更新失败：${error is FormatException ? error.message : '网络或清单错误'}',
      );
    }
  }

  Future<void> download() async {
    if (state.phase != AndroidUpdatePhase.available || state.manifest == null) {
      return;
    }
    final manifest = state.manifest!;
    try {
      state = state.copyWith(
        phase: AndroidUpdatePhase.downloading,
        progress: 0,
        message: '正在下载 Android 更新',
      );
      final apk = await _service.download(
        manifest,
        onBytes: (bytes) {
          if (mounted) state = state.copyWith(progress: bytes / manifest.size);
        },
      );
      if (!mounted) return;
      _apk = apk;
      _failedAutomaticPackage = null;
      state = state.copyWith(
        phase: AndroidUpdatePhase.ready,
        progress: 1,
        message: '更新已校验，等待确认安装',
      );
    } catch (error) {
      if (!mounted) return;
      _apk = null;
      _failedAutomaticPackage = '${manifest.version}:${manifest.sha256}';
      state = state.copyWith(
        phase: AndroidUpdatePhase.available,
        message: error is AndroidUpdateException ? error.message : '下载更新失败',
      );
    }
  }

  Future<bool> install() async {
    final manifest = state.manifest;
    final apk = _apk;
    if (state.phase != AndroidUpdatePhase.ready ||
        manifest == null ||
        apk == null) {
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
    try {
      if (!await _service.isValid(apk, manifest)) {
        state = state.copyWith(
          phase: AndroidUpdatePhase.available,
          message: '更新包校验失败，请重新下载',
        );
        _apk = null;
        return false;
      }
      if (!mounted) return false;
      state = state.copyWith(
        phase: AndroidUpdatePhase.installing,
        message: '正在打开系统安装器',
      );
      final result = await _installer.installUpdate(
        apk.path,
        versionName: manifest.version.substring(
          0,
          manifest.version.lastIndexOf('.'),
        ),
        versionCode: manifest.versionCode,
      );
      if (!mounted) return false;
      state = state.copyWith(
        phase: AndroidUpdatePhase.ready,
        message: switch (result) {
          AndroidApkInstallResult.started => '已打开 Android 系统安装界面，请确认安装',
          AndroidApkInstallResult.permissionDenied => '请允许 RemoteSend 安装应用后重试',
          AndroidApkInstallResult.untrusted => 'APK 的包名、版本或安装签名与当前应用不匹配',
          AndroidApkInstallResult.unavailable => '系统安装器不可用，请稍后重试',
          AndroidApkInstallResult.failed => '无法打开系统安装器，请稍后重试',
        },
      );
      return result == AndroidApkInstallResult.started;
    } catch (_) {
      if (mounted) {
        state = state.copyWith(
          phase: AndroidUpdatePhase.ready,
          message: '安装准备失败',
        );
      }
      return false;
    }
  }
}
