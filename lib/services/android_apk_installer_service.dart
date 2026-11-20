import 'package:flutter/services.dart';

enum AndroidApkInstallResult { started, permissionDenied, unavailable, failed }

class AndroidApkInstallerService {
  final MethodChannel _channel;

  const AndroidApkInstallerService({
    MethodChannel channel = const MethodChannel('remote_send/apk_installer'),
  }) : _channel = channel;

  Future<AndroidApkInstallResult> install(String path) async {
    try {
      final result = await _channel.invokeMethod<String>('install', {
        'path': path,
      });
      return switch (result) {
        'started' => AndroidApkInstallResult.started,
        'permission_denied' => AndroidApkInstallResult.permissionDenied,
        'unavailable' => AndroidApkInstallResult.unavailable,
        _ => AndroidApkInstallResult.failed,
      };
    } on PlatformException {
      return AndroidApkInstallResult.failed;
    } on MissingPluginException {
      return AndroidApkInstallResult.unavailable;
    }
  }
}
