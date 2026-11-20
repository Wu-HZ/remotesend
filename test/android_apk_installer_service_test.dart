import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/services/android_apk_installer_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/android_apk_installer');
  final service = AndroidApkInstallerService(channel: channel);

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('requests installation for the downloaded APK path', () async {
    const path = '/downloads/app.apk';
    MethodCall? call;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (methodCall) async {
          call = methodCall;
          return 'started';
        });

    expect(await service.install(path), AndroidApkInstallResult.started);
    expect(call?.method, 'install');
    expect(call?.arguments, {'path': path});
  });

  test('maps Android permission and installer failures', () async {
    var response = 'permission_denied';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => response);

    expect(
      await service.install('/downloads/app.apk'),
      AndroidApkInstallResult.permissionDenied,
    );
    response = 'unavailable';
    expect(
      await service.install('/downloads/app.apk'),
      AndroidApkInstallResult.unavailable,
    );
    response = 'failed';
    expect(
      await service.install('/downloads/app.apk'),
      AndroidApkInstallResult.failed,
    );
  });
}
