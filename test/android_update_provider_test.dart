import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:remote_send/models/app_config.dart';
import 'package:remote_send/models/upload_queue.dart';
import 'package:remote_send/providers/android_update_provider.dart';
import 'package:remote_send/providers/config_provider.dart';
import 'package:remote_send/providers/upload_queue_provider.dart';
import 'package:remote_send/providers/webdav_provider.dart';
import 'package:remote_send/services/android_apk_installer_service.dart';
import 'package:remote_send/services/android_update_manifest.dart';
import 'package:remote_send/services/android_update_service.dart';
import 'package:remote_send/services/config_service.dart';

class _Config extends ConfigNotifier {
  _Config({bool automatic = false}) : super(ConfigService()) {
    state = AsyncData(
      AppConfig(
        androidUpdateManifestUrl:
            'https://example.org/updates/remotesend/android/app-update.json',
        androidAutoDownloadUpdates: automatic,
      ),
    );
  }
}

class _Service extends AndroidUpdateService {
  _Service(this.root) : super(cacheDirectory: () async => root);
  final Directory root;
  static final apkBytes = [1, 2, 3];
  String? requested;
  bool failCheck = false;
  bool failDownload = false;
  int downloads = 0;

  @override
  Future<AndroidUpdateManifest> check({String? manifestUrl}) async {
    requested = manifestUrl;
    if (failCheck) throw const AndroidUpdateException('HTTP 404');
    return AndroidUpdateManifest(
      version: '1.2.0.11',
      versionCode: 11,
      uri: Uri.parse(
        'https://example.org/updates/remotesend/android/remote_send.apk',
      ),
      sha256: sha256.convert(apkBytes).toString(),
      size: apkBytes.length,
      notes: 'fixed',
    );
  }

  @override
  Future<File> download(
    AndroidUpdateManifest manifest, {
    void Function(int)? onBytes,
  }) async {
    downloads++;
    if (failDownload) throw const AndroidUpdateException('download failed');
    onBytes?.call(apkBytes.length);
    final file = File('${root.path}${Platform.pathSeparator}test.apk');
    await file.writeAsBytes(apkBytes);
    return file;
  }
}

class _Installer extends AndroidApkInstallerService {
  String? path;
  String? version;
  int? code;
  AndroidApkInstallResult result = AndroidApkInstallResult.started;
  @override
  Future<AndroidApkInstallResult> installUpdate(
    String path, {
    required String versionName,
    required int versionCode,
  }) async {
    this.path = path;
    version = versionName;
    code = versionCode;
    return result;
  }
}

class _Uploads extends UploadQueueNotifier {
  _Uploads(Ref ref) : super(ref.read(webDavFilesServiceProvider), ref) {
    state = const UploadQueueState(
      items: [
        UploadItem(
          id: 'busy',
          localPath: 'a',
          remotePath: 'a',
          fileName: 'a',
          fileSize: 1,
        ),
      ],
    );
  }
}

void main() {
  late Directory root;
  late _Service service;
  late _Installer installer;
  late ProviderContainer container;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'RemoteSend',
      packageName: androidUpdatePackageName,
      version: '1.2.0',
      buildNumber: '10',
      buildSignature: '',
    );
    root = await Directory.systemTemp.createTemp(
      'android-update-provider-test-',
    );
    service = _Service(root);
    installer = _Installer();
    container = ProviderContainer(
      overrides: [
        configProvider.overrideWith((ref) => _Config()),
        androidUpdateServiceProvider.overrideWithValue(service),
        androidUpdateInstallerProvider.overrideWithValue(installer),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await root.delete(recursive: true);
  });

  test(
    'manual check, verified download, cached ready state and install intent',
    () async {
      final notifier = container.read(androidUpdateProvider.notifier);
      await notifier.check(manual: true);
      expect(
        service.requested,
        'https://example.org/updates/remotesend/android/app-update.json',
      );
      var state = container.read(androidUpdateProvider);
      expect(state.currentVersion, '1.2.0.10');
      expect(state.phase, AndroidUpdatePhase.available);
      expect(state.lastChecked, isNotNull);
      await notifier.download();
      state = container.read(androidUpdateProvider);
      expect(state.phase, AndroidUpdatePhase.ready);
      expect(state.progress, 1);
      await notifier.check();
      await notifier.check(manual: true);
      expect(
        container.read(androidUpdateProvider).phase,
        AndroidUpdatePhase.ready,
      );
      expect(service.downloads, 1);
      expect(await notifier.install(), isTrue);
      expect(installer.version, '1.2.0');
      expect(installer.code, 11);
      expect(installer.path, endsWith('test.apk'));
    },
  );

  test(
    'background check downloads by default and does not redownload ready APK',
    () async {
      final auto = ProviderContainer(
        overrides: [
          configProvider.overrideWith((ref) => _Config(automatic: true)),
          androidUpdateServiceProvider.overrideWithValue(service),
          androidUpdateInstallerProvider.overrideWithValue(installer),
        ],
      );
      try {
        final notifier = auto.read(androidUpdateProvider.notifier);
        await notifier.check();
        expect(
          auto.read(androidUpdateProvider).phase,
          AndroidUpdatePhase.ready,
        );
        await notifier.check();
        expect(service.downloads, 1);
      } finally {
        auto.dispose();
      }
    },
  );

  test('automatic failures require manual retry rather than a loop', () async {
    service.failDownload = true;
    final auto = ProviderContainer(
      overrides: [
        configProvider.overrideWith((ref) => _Config(automatic: true)),
        androidUpdateServiceProvider.overrideWithValue(service),
        androidUpdateInstallerProvider.overrideWithValue(installer),
      ],
    );
    try {
      final notifier = auto.read(androidUpdateProvider.notifier);
      await notifier.check();
      await notifier.check(manual: true);
      expect(service.downloads, 1);
      expect(
        auto.read(androidUpdateProvider).phase,
        AndroidUpdatePhase.available,
      );
      service.failDownload = false;
      await notifier.download();
      expect(auto.read(androidUpdateProvider).phase, AndroidUpdatePhase.ready);
    } finally {
      auto.dispose();
    }
  });

  test('queued transfer blocks the system installer', () async {
    final busy = ProviderContainer(
      overrides: [
        configProvider.overrideWith((ref) => _Config()),
        androidUpdateServiceProvider.overrideWithValue(service),
        androidUpdateInstallerProvider.overrideWithValue(installer),
        uploadQueueProvider.overrideWith((ref) => _Uploads(ref)),
      ],
    );
    try {
      final notifier = busy.read(androidUpdateProvider.notifier);
      await notifier.check(manual: true);
      await notifier.download();
      expect(await notifier.install(), isFalse);
      expect(installer.path, isNull);
      expect(busy.read(androidUpdateProvider).message, contains('文件传输'));
    } finally {
      busy.dispose();
    }
  });

  test(
    'damaged cached APK is rejected immediately before installation',
    () async {
      final notifier = container.read(androidUpdateProvider.notifier);
      await notifier.check(manual: true);
      await notifier.download();
      await File(
        installer.path ?? '${root.path}${Platform.pathSeparator}test.apk',
      ).writeAsBytes([1, 2, 4]);
      expect(await notifier.install(), isFalse);
      expect(installer.path, isNull);
      expect(
        container.read(androidUpdateProvider).phase,
        AndroidUpdatePhase.available,
      );
    },
  );

  test(
    'failed check is visible and does not mark a successful check time',
    () async {
      service.failCheck = true;
      await container.read(androidUpdateProvider.notifier).check(manual: true);
      expect(
        container.read(androidUpdateProvider).phase,
        AndroidUpdatePhase.failed,
      );
      expect(
        container.read(androidUpdateProvider).message,
        contains('HTTP 404'),
      );
      expect(
        (await SharedPreferences.getInstance()).getString(
          'android_update_last_checked',
        ),
        isNull,
      );
    },
  );

  test('config v18 roundtrip preserves Android policy and Windows policy', () {
    final config = AppConfig(
      androidUpdateManifestUrl:
          'https://example.org/updates/remotesend/android/app-update.json',
      androidAutoDownloadUpdates: false,
      windowsAutoDownloadUpdates: false,
    );
    final decoded = AppConfig.fromJsonString(config.toJsonString());
    expect(decoded.version, AppConfig.currentVersion);
    expect(decoded.androidUpdateManifestUrl, config.androidUpdateManifestUrl);
    expect(decoded.androidAutoDownloadUpdates, isFalse);
    expect(decoded.windowsAutoDownloadUpdates, isFalse);
    expect(
      decoded
          .copyWith(androidAutoDownloadUpdates: true)
          .androidAutoDownloadUpdates,
      isTrue,
    );
    expect(
      decoded.copyWithNullActiveServers().androidUpdateManifestUrl,
      config.androidUpdateManifestUrl,
    );
    expect(
      AppConfig.fromJson({
        'version': 17,
        'servers': [],
      }).androidAutoDownloadUpdates,
      isTrue,
    );
  });
}
