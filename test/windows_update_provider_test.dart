import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:remote_send/models/app_config.dart';
import 'package:remote_send/models/upload_queue.dart';
import 'package:remote_send/providers/config_provider.dart';
import 'package:remote_send/providers/windows_update_provider.dart';
import 'package:remote_send/providers/upload_queue_provider.dart';
import 'package:remote_send/providers/webdav_provider.dart';
import 'package:remote_send/services/config_service.dart';
import 'package:remote_send/services/windows_update_installer.dart';
import 'package:remote_send/services/windows_update_manifest.dart';
import 'package:remote_send/services/windows_update_service.dart';

class _Config extends ConfigNotifier {
  _Config({bool autoDownload = false}) : super(ConfigService()) {
    state = AsyncData(
      AppConfig(
        windowsUpdateManifestUrl:
            'https://example.org/updates/remotesend/app-update.json',
        windowsAutoDownloadUpdates: autoDownload,
      ),
    );
  }
}

class _Service extends WindowsUpdateService {
  _Service(this.root);
  final Directory root;
  String? requested;
  bool fail = false;
  bool failDownload = false;
  int downloads = 0;
  @override
  Future<Directory> cacheDirectory() async => root;
  @override
  Future<WindowsUpdateManifest> check({String? manifestUrl}) async {
    requested = manifestUrl;
    if (fail) throw const WindowsUpdateException('HTTP 404');
    return WindowsUpdateManifest(
      version: '1.2.0.7',
      uri: Uri.parse('https://example.org/updates/remotesend/remote_send.zip'),
      sha256: 'a' * 64,
      size: 3,
      notes: 'fixed',
    );
  }

  @override
  Future<File> download(
    WindowsUpdateManifest manifest, {
    void Function(int)? onBytes,
  }) async {
    downloads++;
    if (failDownload) throw const WindowsUpdateException('download error');
    onBytes?.call(3);
    final file = File('${root.path}${Platform.pathSeparator}test.zip');
    await file.writeAsBytes([1, 2, 3]);
    return file;
  }
}

class _Uploads extends UploadQueueNotifier {
  void clear() => state = const UploadQueueState();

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

class _HandoffInstaller extends _Installer {
  _HandoffInstaller(super.root, {this.gate, this.onLaunch, this.failure});
  final Completer<void>? gate;
  final void Function()? onLaunch;
  final WindowsUpdateException? failure;
  int launches = 0, cancellations = 0;
  @override
  Future<void> launch({
    required WindowsUpdateStage stage,
    required WindowsUpdateManifest manifest,
    required String installDirectory,
    required int currentPid,
    required String statusFile,
  }) async {
    launches++;
    onLaunch?.call();
    await gate?.future;
    if (failure != null) throw failure!;
  }

  @override
  Future<void> cancelLaunch(WindowsUpdateStage stage) async {
    cancellations++;
  }
}

class _Installer extends WindowsUpdateInstaller {
  const _Installer(this.root);
  final Directory root;
  @override
  Future<WindowsUpdateStage> prepare(
    File package,
    WindowsUpdateManifest manifest, {
    Directory? tempRoot,
  }) async {
    final stage = Directory('${root.path}${Platform.pathSeparator}stage');
    await Directory(
      '${stage.path}${Platform.pathSeparator}app',
    ).create(recursive: true);
    return WindowsUpdateStage(stage, ['remote_send.exe']);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late ProviderContainer container;
  late _Service service;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'RemoteSend',
      packageName: 'remote_send',
      version: '1.2.0',
      buildNumber: '6',
      buildSignature: '',
    );
    root = await Directory.systemTemp.createTemp(
      'windows-updater-provider-test-',
    );
    service = _Service(root);
    container = ProviderContainer(
      overrides: [
        configProvider.overrideWith((ref) => _Config()),
        windowsUpdateServiceProvider.overrideWithValue(service),
        windowsUpdateInstallerProvider.overrideWithValue(_Installer(root)),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await root.delete(recursive: true);
  });

  test(
    'checks override, compares Flutter build code, downloads and stages',
    () async {
      final notifier = container.read(windowsUpdateProvider.notifier);
      await notifier.check(manual: true);
      expect(
        service.requested,
        'https://example.org/updates/remotesend/app-update.json',
      );
      var state = container.read(windowsUpdateProvider);
      expect(state.currentVersion, '1.2.0.6');
      expect(state.phase, WindowsUpdatePhase.available);
      expect(state.lastChecked, isNotNull);
      await notifier.download();
      state = container.read(windowsUpdateProvider);
      expect(state.phase, WindowsUpdatePhase.ready);
      expect(state.progress, 1);
      expect(service.downloads, 1);
      await notifier
          .check(); // focus/background checks must not discard the stage
      expect(
        container.read(windowsUpdateProvider).phase,
        WindowsUpdatePhase.ready,
      );
      await notifier.check(manual: true);
      expect(
        container.read(windowsUpdateProvider).phase,
        WindowsUpdatePhase.ready,
      );
      expect(service.downloads, 1);
    },
  );

  test(
    'automatic checks download and stage a verified update without a second click',
    () async {
      final autoContainer = ProviderContainer(
        overrides: [
          configProvider.overrideWith((ref) => _Config(autoDownload: true)),
          windowsUpdateServiceProvider.overrideWithValue(service),
          windowsUpdateInstallerProvider.overrideWithValue(_Installer(root)),
        ],
      );
      try {
        await autoContainer.read(windowsUpdateProvider.notifier).check();
        expect(
          autoContainer.read(windowsUpdateProvider).phase,
          WindowsUpdatePhase.ready,
        );
        expect(service.downloads, 1);
        await autoContainer.read(windowsUpdateProvider.notifier).check();
        expect(service.downloads, 1);
      } finally {
        autoContainer.dispose();
      }
    },
  );

  test(
    'automatic download fails once and manual retry remains available',
    () async {
      service.failDownload = true;
      final autoContainer = ProviderContainer(
        overrides: [
          configProvider.overrideWith((ref) => _Config(autoDownload: true)),
          windowsUpdateServiceProvider.overrideWithValue(service),
          windowsUpdateInstallerProvider.overrideWithValue(_Installer(root)),
        ],
      );
      try {
        final notifier = autoContainer.read(windowsUpdateProvider.notifier);
        await notifier.check();
        expect(
          autoContainer.read(windowsUpdateProvider).phase,
          WindowsUpdatePhase.available,
        );
        expect(service.downloads, 1);
        await notifier.check(manual: true);
        expect(service.downloads, 1);
        service.failDownload = false;
        await notifier.download();
        expect(
          autoContainer.read(windowsUpdateProvider).phase,
          WindowsUpdatePhase.ready,
        );
        expect(service.downloads, 2);
      } finally {
        autoContainer.dispose();
      }
    },
  );

  test('a transfer queued after staging prevents restart', () async {
    final busyContainer = ProviderContainer(
      overrides: [
        configProvider.overrideWith((ref) => _Config()),
        windowsUpdateServiceProvider.overrideWithValue(service),
        windowsUpdateInstallerProvider.overrideWithValue(_Installer(root)),
        uploadQueueProvider.overrideWith((ref) => _Uploads(ref)),
      ],
    );
    try {
      final notifier = busyContainer.read(windowsUpdateProvider.notifier);
      await notifier.check(manual: true);
      await notifier.download();
      expect(
        busyContainer.read(windowsUpdateProvider).phase,
        WindowsUpdatePhase.ready,
      );
      expect(await notifier.install(), isFalse);
      expect(
        busyContainer.read(windowsUpdateProvider).phase,
        WindowsUpdatePhase.ready,
      );
      expect(
        busyContainer.read(windowsUpdateProvider).message,
        contains('文件传输'),
      );
    } finally {
      busyContainer.dispose();
    }
  });

  group('installation requires acknowledged handoff', () {
    int destroys = 0;
    bool failDestroy = false;
    setUp(() {
      destroys = 0;
      failDestroy = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('window_manager'), (
            call,
          ) async {
            if (call.method == 'destroy') {
              throw StateError('Updates must use the normal WM_CLOSE path');
            }
            if (call.method == 'close') {
              destroys++;
              if (failDestroy) {
                throw PlatformException(code: 'test_destroy_failed');
              }
            }
            return null;
          });
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('window_manager'),
            null,
          );
    });

    ProviderContainer withInstaller(
      _HandoffInstaller installer, {
      bool queueTransfer = false,
    }) => ProviderContainer(
      overrides: [
        configProvider.overrideWith((ref) => _Config(autoDownload: true)),
        windowsUpdateServiceProvider.overrideWithValue(service),
        windowsUpdateInstallerProvider.overrideWithValue(installer),
        if (queueTransfer)
          uploadQueueProvider.overrideWith((ref) => _Uploads(ref)),
      ],
    );

    test('a failed helper never destroys the application', () async {
      final installer = _HandoffInstaller(
        root,
        failure: const WindowsUpdateException('helper failed before handoff'),
      );
      final local = withInstaller(installer);
      try {
        final notifier = local.read(windowsUpdateProvider.notifier);
        await notifier.check();
        expect(await notifier.install(), isFalse);
        expect(destroys, 0);
        expect(installer.cancellations, 1);
        expect(local.read(windowsUpdateProvider).message, contains('软件未退出'));
      } finally {
        local.dispose();
      }
    });

    test(
      'only an acknowledged helper permits exit; double clicks do not relaunch',
      () async {
        final gate = Completer<void>();
        final launched = Completer<void>();
        final installer = _HandoffInstaller(
          root,
          gate: gate,
          onLaunch: launched.complete,
        );
        final local = withInstaller(installer);
        try {
          final notifier = local.read(windowsUpdateProvider.notifier);
          await notifier.check();
          final installing = notifier.install();
          await launched.future;
          expect(installer.launches, 1);
          expect(destroys, 0);
          expect(await notifier.install(), isFalse);
          expect(installer.launches, 1);
          gate.complete();
          expect(await installing, isTrue);
          expect(destroys, 1);
        } finally {
          if (!gate.isCompleted) gate.complete();
          local.dispose();
        }
      },
    );

    test(
      'a transfer arriving during handoff cancels the helper and prevents exit',
      () async {
        late ProviderContainer local;
        final installer = _HandoffInstaller(
          root,
          onLaunch: () {
            // Recreate the queue with a new pending upload after the initial idle check.
            local.invalidate(uploadQueueProvider);
            local.read(uploadQueueProvider);
          },
        );
        local = withInstaller(installer, queueTransfer: true);
        try {
          final queue = local.read(uploadQueueProvider.notifier) as _Uploads;
          queue.clear();
          final notifier = local.read(windowsUpdateProvider.notifier);
          await notifier.check();
          expect(await notifier.install(), isFalse);
          expect(installer.launches, 1);
          expect(installer.cancellations, 1);
          expect(destroys, 0);
          expect(
            local.read(windowsUpdateProvider).phase,
            WindowsUpdatePhase.ready,
          );
        } finally {
          local.dispose();
        }
      },
    );

    test('a failed window close cancels the waiting helper', () async {
      failDestroy = true;
      final installer = _HandoffInstaller(root);
      final local = withInstaller(installer);
      try {
        final notifier = local.read(windowsUpdateProvider.notifier);
        await notifier.check();
        expect(await notifier.install(), isFalse);
        expect(destroys, 1);
        expect(installer.cancellations, 1);
        expect(
          local.read(windowsUpdateProvider).phase,
          WindowsUpdatePhase.failed,
        );
      } finally {
        local.dispose();
      }
    });
  });

  test(
    'installed update with an abnormal previous exit remains a visible failure',
    () async {
      await File(
        '${root.path}${Platform.pathSeparator}update-status.json',
      ).writeAsString(
        '{"status":"completed_with_exit_error","version":"1.2.0.6","previousExitCode":-1073740771}',
      );
      await container.read(windowsUpdateProvider.notifier).check();
      expect(container.read(windowsUpdateProvider).installFailed, isTrue);
      expect(
        container.read(windowsUpdateProvider).installResult,
        contains('未正常退出'),
      );
    },
  );

  test('a completed label cannot hide a recorded nonzero exit', () async {
    await File(
      '${root.path}${Platform.pathSeparator}update-status.json',
    ).writeAsString(
      '{"status":"completed","version":"1.2.0.6","previousExitCode":1}',
    );
    await container.read(windowsUpdateProvider.notifier).check();
    expect(container.read(windowsUpdateProvider).installFailed, isTrue);
  });

  test('cancelled handoff is a nonfatal final result', () async {
    await File(
      '${root.path}${Platform.pathSeparator}update-status.json',
    ).writeAsString(
      '{"status":"cancelled","version":"1.2.0.7","message":"cancelled safely"}',
    );
    await container.read(windowsUpdateProvider.notifier).check();
    expect(
      container.read(windowsUpdateProvider).installResult,
      'cancelled safely',
    );
    expect(container.read(windowsUpdateProvider).installFailed, isFalse);
  });

  test('check failure is nonfatal and visible', () async {
    service.fail = true;
    final notifier = container.read(windowsUpdateProvider.notifier);
    await notifier.check(manual: true);
    final state = container.read(windowsUpdateProvider);
    expect(state.phase, WindowsUpdatePhase.failed);
    expect(state.message, contains('HTTP 404'));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('windows_update_last_checked'), isNull);
  });

  test('failed rollback remains visible after the next check', () async {
    await File(
      '${root.path}${Platform.pathSeparator}update-status.json',
    ).writeAsString(
      '{"status":"failed","version":"1.2.0.7","message":"rollback failed"}',
    );
    await container.read(windowsUpdateProvider.notifier).check(manual: true);
    final state = container.read(windowsUpdateProvider);
    expect(state.phase, WindowsUpdatePhase.available);
    expect(state.installResult, 'rollback failed');
    expect(state.installFailed, isTrue);
  });

  test(
    'transient helper status becomes visible when rollback finishes',
    () async {
      final status = File(
        '${root.path}${Platform.pathSeparator}update-status.json',
      );
      await status.writeAsString('{"status":"installing","version":"1.2.0.7"}');
      final notifier = container.read(windowsUpdateProvider.notifier);
      await notifier.check(manual: true);
      expect(container.read(windowsUpdateProvider).installResult, isEmpty);
      await status.writeAsString(
        '{"status":"failed","version":"1.2.0.7","message":"copy failed; rollback completed"}',
      );
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      expect(
        container.read(windowsUpdateProvider).installResult,
        contains('rollback completed'),
      );
      expect(await status.exists(), isFalse);
    },
  );

  test('manifest source survives config JSON roundtrip and copying', () {
    final config = AppConfig(
      windowsUpdateManifestUrl:
          'https://example.org/updates/remotesend/app-update.json',
    );
    final decoded = AppConfig.fromJsonString(config.toJsonString());
    expect(decoded.windowsUpdateManifestUrl, config.windowsUpdateManifestUrl);
    expect(decoded.windowsAutoDownloadUpdates, isTrue);
    expect(
      decoded
          .copyWith(windowsAutoDownloadUpdates: false)
          .windowsAutoDownloadUpdates,
      isFalse,
    );
    expect(
      decoded.copyWith(startPage: 'files').windowsUpdateManifestUrl,
      config.windowsUpdateManifestUrl,
    );
    expect(
      AppConfig.fromJson({
        'version': 15,
        'servers': [],
      }).windowsUpdateManifestUrl,
      isEmpty,
    );
    expect(
      AppConfig.fromJson({
        'version': 16,
        'servers': [],
      }).windowsAutoDownloadUpdates,
      isTrue,
    );
  });
}
