import 'package:flutter/services.dart';

enum AndroidApkInstallResult {
  started,
  permissionDenied,
  unavailable,
  untrusted,
  failed,
}

class AndroidApkInstallerService {
  final MethodChannel _channel;

  const AndroidApkInstallerService({
    MethodChannel channel = const MethodChannel('remote_send/apk_installer'),
  }) : _channel = channel;

  Future<AndroidApkInstallResult> install(String path) =>
      _invoke('install', {'path': path});

  /// The update path additionally verifies APK package, code, and installed
  /// signing certificate natively before opening Android's system installer.
  Future<AndroidApkInstallResult> installUpdate(
    String path, {
    required String versionName,
    required int versionCode,
  }) => _invoke('installUpdate', {
    'path': path,
    'versionName': versionName,
    'versionCode': versionCode,
  });

  Future<AndroidApkInstallResult> _invoke(
    String method,
    Map<String, Object> arguments,
  ) async {
    try {
      final result = await _channel.invokeMethod<String>(method, arguments);
      return switch (result) {
        'started' => AndroidApkInstallResult.started,
        'permission_denied' => AndroidApkInstallResult.permissionDenied,
        'unavailable' => AndroidApkInstallResult.unavailable,
        'untrusted' => AndroidApkInstallResult.untrusted,
        _ => AndroidApkInstallResult.failed,
      };
    } on PlatformException {
      return AndroidApkInstallResult.failed;
    } on MissingPluginException {
      return AndroidApkInstallResult.unavailable;
    }
  }
}
