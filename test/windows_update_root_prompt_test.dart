import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:remote_send/main.dart';
import 'package:remote_send/models/app_config.dart';
import 'package:remote_send/models/upload_queue.dart';
import 'package:remote_send/providers/app_visibility_provider.dart';
import 'package:remote_send/providers/config_provider.dart';
import 'package:remote_send/providers/windows_update_provider.dart';
import 'package:remote_send/providers/upload_queue_provider.dart';
import 'package:remote_send/providers/webdav_provider.dart';
import 'package:remote_send/services/config_service.dart';
import 'package:remote_send/services/windows_update_installer.dart';
import 'package:remote_send/services/windows_update_manifest.dart';
import 'package:remote_send/services/windows_update_service.dart';
import 'package:remote_send/widgets/windows_update_prompt.dart';

class _Config extends ConfigNotifier {
  _Config() : super(ConfigService()) {
    state = AsyncData(AppConfig());
  }
  @override
  Future<void> initialize() async {}
}

class _Uploads extends UploadQueueNotifier {
  _Uploads(Ref ref) : super(ref.read(webDavFilesServiceProvider), ref);
  void pending() => state = const UploadQueueState(
    items: [
      UploadItem(
        id: '1',
        localPath: 'x',
        remotePath: 'x',
        fileName: 'x',
        fileSize: 1,
      ),
    ],
  );
  void clear() => state = const UploadQueueState();
}

class _Updates extends WindowsUpdateNotifier {
  _Updates(Ref ref)
    : super(ref, WindowsUpdateService(), const WindowsUpdateInstaller());
  int installs = 0;
  @override
  Future<void> check({bool manual = false}) async {}
  @override
  Future<bool> install() async {
    installs++;
    return true;
  }

  void ready() {
    state = WindowsUpdateState(
      phase: WindowsUpdatePhase.ready,
      currentVersion: '1.2.0.8',
      manifest: WindowsUpdateManifest(
        version: '1.2.0.9',
        uri: Uri.parse(
          'https://example.org/updates/remotesend/remote_send.zip',
        ),
        sha256: 'b' * 64,
        size: 100,
        notes: 'Verified package',
      ),
    );
  }
}

void main() {
  testWidgets(
    'verified package prompts once when foreground and waits for user consent',
    (tester) async {
      if (!Platform.isWindows) return;
      SharedPreferences.setMockInitialValues({});
      late _Updates updates;
      final container = ProviderContainer(
        overrides: [
          configProvider.overrideWith((ref) => _Config()),
          windowsUpdateProvider.overrideWith((ref) => updates = _Updates(ref)),
        ],
      );
      addTearDown(container.dispose);
      tester.view.physicalSize = const Size(880, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      container.read(appForegroundProvider.notifier).state = true;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const RemoteSendApp(),
        ),
      );
      await tester.pump();
      updates.ready();
      await tester.pumpAndSettle();
      expect(find.byType(WindowsUpdatePrompt), findsOneWidget);
      expect(updates.installs, 0);
      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();
      expect(find.byType(WindowsUpdatePrompt), findsNothing);
      expect(updates.installs, 0);
      updates.ready();
      await tester.pump(const Duration(seconds: 3));
      expect(find.byType(WindowsUpdatePrompt), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('pending file transfers defer the install prompt', (
    tester,
  ) async {
    if (!Platform.isWindows) return;
    SharedPreferences.setMockInitialValues({});
    late _Updates updates;
    late _Uploads uploads;
    final container = ProviderContainer(
      overrides: [
        configProvider.overrideWith((ref) => _Config()),
        windowsUpdateProvider.overrideWith((ref) => updates = _Updates(ref)),
        uploadQueueProvider.overrideWith((ref) => uploads = _Uploads(ref)),
      ],
    );
    addTearDown(container.dispose);
    tester.view.physicalSize = const Size(880, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const RemoteSendApp(),
      ),
    );
    await tester.pump();
    container.read(appForegroundProvider.notifier).state = true;
    uploads.pending();
    updates.ready();
    await tester.pump(const Duration(seconds: 4));
    expect(find.byType(WindowsUpdatePrompt), findsNothing);
    uploads.clear();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.byType(WindowsUpdatePrompt), findsOneWidget);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('background defers prompt and only consent calls install', (
    tester,
  ) async {
    if (!Platform.isWindows) return;
    SharedPreferences.setMockInitialValues({});
    late _Updates updates;
    final container = ProviderContainer(
      overrides: [
        configProvider.overrideWith((ref) => _Config()),
        windowsUpdateProvider.overrideWith((ref) => updates = _Updates(ref)),
      ],
    );
    addTearDown(container.dispose);
    tester.view.physicalSize = const Size(880, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const RemoteSendApp(),
      ),
    );
    await tester.pump();
    container.read(appForegroundProvider.notifier).state = false;
    updates.ready();
    await tester.pump(const Duration(seconds: 4));
    expect(find.byType(WindowsUpdatePrompt), findsNothing);
    container.read(appForegroundProvider.notifier).state = true;
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.byType(WindowsUpdatePrompt), findsOneWidget);
    await tester.tap(find.text('Install and restart'));
    await tester.pumpAndSettle();
    expect(updates.installs, 1);
    await tester.pumpWidget(const SizedBox());
  });
}
