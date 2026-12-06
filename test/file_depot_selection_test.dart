import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart' show CancelToken;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/l10n/app_localizations.dart';
import 'package:remote_send/models/app_config.dart';
import 'package:remote_send/models/server_config.dart';
import 'package:remote_send/providers/camera_capture_provider.dart';
import 'package:remote_send/providers/config_provider.dart';
import 'package:remote_send/providers/download_path_provider.dart';
import 'package:remote_send/providers/download_state_provider.dart';
import 'package:remote_send/providers/download_cache_provider.dart';
import 'package:remote_send/providers/pending_upload_provider.dart';
import 'package:remote_send/providers/webdav_provider.dart';
import 'package:remote_send/screens/file_depot_screen.dart';
import 'package:remote_send/screens/file_preview_screen.dart';
import 'package:remote_send/widgets/storage_usage_widget.dart';
import 'package:remote_send/services/config_service.dart';
import 'package:remote_send/services/webdav_exceptions.dart';
import 'package:remote_send/services/webdav_service.dart';

class _Config extends ConfigNotifier {
  _Config(AppConfig config) : super(ConfigService()) {
    state = AsyncData(config);
  }

  void enableServerForTest(ServerConfig server) {
    state = AsyncData(
      state.requireValue.copyWith(
        servers: [...state.requireValue.servers, server],
      ),
    );
  }
}

class _Connected extends ConnectionNotifier {
  _Connected(super.service) {
    state = const ConnectionStatus(state: WebDavConnectionState.connected);
  }
}

class _Files extends WebDavService {
  final previewPaths = <String>[];
  final downloadedPaths = <String>[];
  final deletedPaths = <String>[];
  final movedPaths = <String>[];
  final moveAttempts = <String>[];
  final failedMoves = <String>{};
  final failedDeletes = <String>{};
  final failedDownloads = <String>{};
  bool includeNestedFile = false;
  bool includeManyFiles = false;

  @override
  Future<WebDavResult<bool>> downloadFile(
    String remoteName,
    String localPath, {
    void Function(int, int)? onProgress,
    CancelToken? cancelToken,
  }) async {
    downloadedPaths.add(remoteName);
    if (failedDownloads.contains(remoteName)) {
      return const WebDavResult.failure(
        WebDavConfigException(message: 'download failed'),
      );
    }
    await File(localPath).parent.create(recursive: true);
    await File(localPath).writeAsString('abc');
    onProgress?.call(3, 3);
    return const WebDavResult.success(true);
  }

  @override
  Future<WebDavResult<int>> downloadFolder(
    String remoteFolderName,
    String localFolderPath, {
    CancelToken? cancelToken,
    void Function(RemoteFileInfo, WebDavResult<bool>)? onFileResult,
    void Function(List<RemoteFileInfo>)? onFilesCollected,
    void Function(String, int, int, int, int)? onProgress,
  }) async {
    downloadedPaths.add(remoteFolderName);
    await Directory(localFolderPath).create(recursive: true);
    return const WebDavResult.success(0);
  }

  @override
  Future<WebDavResult<bool>> moveFile(
    String remoteName,
    String destinationPath, {
    bool isDirectory = false,
  }) async {
    moveAttempts.add(remoteName);
    if (failedMoves.contains(remoteName)) {
      return const WebDavResult.failure(
        WebDavConfigException(message: 'move failed'),
      );
    }
    movedPaths.add(remoteName);
    return const WebDavResult.success(true);
  }

  @override
  Future<WebDavResult<bool>> deleteFile(String remoteName) async {
    deletedPaths.add(remoteName);
    return failedDeletes.contains(remoteName)
        ? const WebDavResult.failure(WebDavConfigException(message: 'denied'))
        : const WebDavResult.success(true);
  }

  @override
  Future<WebDavResult<Uint8List>> readFilePreview(
    String remoteName, {
    required int maxBytes,
    CancelToken? cancelToken,
  }) async {
    previewPaths.add(remoteName);
    return WebDavResult.success(
      Uint8List.fromList(utf8.encode('preview text')),
    );
  }

  @override
  Future<WebDavResult<List<RemoteFile>>> listFiles([String? subPath]) async {
    if (subPath == 'folder' && includeNestedFile) {
      return const WebDavResult.success([
        RemoteFile(
          name: 'nested.txt',
          path: '/RemoteSend/Files/folder/nested.txt',
          size: 3,
          isDirectory: false,
        ),
      ]);
    }
    if (subPath != null && subPath.isNotEmpty) {
      return const WebDavResult.success([]);
    }
    return WebDavResult.success([
      for (final name in [
        'a.txt',
        'b.txt',
        'c.txt',
        'd.txt',
        'folder',
        if (includeManyFiles) ...[for (var i = 0; i < 25; i++) 'extra_$i.txt'],
      ])
        if (!movedPaths.contains(name))
          RemoteFile(
            name: name,
            path: '/RemoteSend/Files/$name',
            size: 3,
            modifiedTime: DateTime.utc(2026),
            isDirectory: name == 'folder',
          ),
    ]);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer container;
  late Directory root;
  late _Config config;
  late _Files service;
  final server = ServerConfig(
    id: 'files',
    name: 'Files',
    serverUrl: 'https://example.invalid/dav',
    username: 'user',
    password: 'pass',
    createdAt: DateTime(2026),
  );

  final otherServer = ServerConfig(
    id: 'other',
    name: 'Other',
    serverUrl: 'https://example.invalid/other',
    username: 'user',
    password: 'pass',
    createdAt: DateTime(2026),
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp('file_depot_selection_');
    service = _Files();
    config = _Config(
      AppConfig(
        servers: [server],
        activeFilesServerId: server.id,
        downloadLocation: root.path,
      ),
    );
    container = ProviderContainer(
      overrides: [
        configProvider.overrideWith((ref) => config),
        cameraSupportedProvider.overrideWithValue(false),
        windowsNativeDragAndDropSupportedProvider.overrideWithValue(false),
        webDavFilesServiceProvider.overrideWithValue(service),
        downloadSourceServiceProvider.overrideWithValue((server) => service),
        filesConnectionStatusProvider.overrideWith(
          (ref) => _Connected(service),
        ),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await root.delete(recursive: true);
  });

  void enableNativeWindowsDrag() {
    container.dispose();
    container = ProviderContainer(
      overrides: [
        configProvider.overrideWith((ref) => config),
        cameraSupportedProvider.overrideWithValue(false),
        windowsNativeDragAndDropSupportedProvider.overrideWithValue(true),
        webDavFilesServiceProvider.overrideWithValue(service),
        downloadSourceServiceProvider.overrideWithValue((server) => service),
        filesConnectionStatusProvider.overrideWith(
          (ref) => _Connected(service),
        ),
      ],
    );
  }

  Future<void> show(
    WidgetTester tester, {
    bool isActive = true,
    Size size = const Size(1100, 880),
    TargetPlatform? platform,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: platform == null ? null : ThemeData(platform: platform),
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: FileDepotScreen(isActive: isActive),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  bool selected(WidgetTester tester, String name) {
    final tile = find.ancestor(
      of: find.text(name),
      matching: find.byType(ListTile),
    );
    return tester.widget<ListTile>(tile).selected;
  }

  Color rowColor(WidgetTester tester, String name) {
    final row = find.byKey(ValueKey('file-row-$name'));
    final decoration = tester.widget<AnimatedContainer>(row).decoration;
    return (decoration! as BoxDecoration).color!;
  }

  Future<void> swipe(WidgetTester tester, String name, double distance) async {
    await tester.drag(find.text(name), Offset(distance, 0));
    await tester.pumpAndSettle();
  }

  Future<void> waitForDownloads(
    WidgetTester tester,
    int expected, {
    bool drainTimers = true,
  }) async {
    for (var attempt = 0; attempt < 200; attempt++) {
      if (service.downloadedPaths.length == expected &&
          !container.read(downloadStateProvider).isDownloading) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    if (drainTimers) {
      await tester.pump(const Duration(minutes: 5));
      await tester.pumpAndSettle();
    }
  }

  testWidgets('Android file menu offers sharing for files', (tester) async {
    await show(tester, platform: TargetPlatform.android);
    await tester.tap(find.byKey(const ValueKey('file-actions-a.txt')));
    await tester.pumpAndSettle();
    expect(find.text('分享'), findsOneWidget);
  });

  testWidgets('Android selection toolbar exposes multi-file sharing', (
    tester,
  ) async {
    await show(tester, platform: TargetPlatform.android);
    await swipe(tester, 'a.txt', 110);
    await tester.tap(find.text('b.txt'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('分享'), findsOneWidget);
  });

  testWidgets('Android never offers a partial share with selected folders', (
    tester,
  ) async {
    await show(tester, platform: TargetPlatform.android);
    await swipe(tester, 'a.txt', 110);
    await tester.tap(find.text('folder'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('分享'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('file-actions-folder')));
    await tester.pumpAndSettle();
    expect(find.text('分享'), findsNothing);
  });

  testWidgets(
    'Windows cached-path drag forbids an external move of local cache',
    (tester) async {
      enableNativeWindowsDrag();
      await show(tester, platform: TargetPlatform.windows);
      final dragWidget = tester.widget<DragItemWidget>(
        find
            .ancestor(
              of: find.text('a.txt'),
              matching: find.byType(DragItemWidget),
            )
            .first,
      );
      expect(dragWidget.allowedOperations(), [DropOperation.copy]);
    },
  );

  testWidgets('selected file menu downloads every selected file', (
    tester,
  ) async {
    await show(tester);
    await swipe(tester, 'a.txt', 110);
    await tester.tap(find.text('b.txt'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('file-actions-a.txt')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<String>, '下载所选项目'));
    await tester.pumpAndSettle();
    await waitForDownloads(tester, 2);
    expect(service.downloadedPaths, ['a.txt', 'b.txt']);
  });

  testWidgets('unselected row menu still acts on the visible selection', (
    tester,
  ) async {
    await show(tester);
    await swipe(tester, 'a.txt', 110);
    await tester.tap(find.text('b.txt'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('file-actions-c.txt')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<String>, '下载所选项目'));
    await tester.pumpAndSettle();
    await waitForDownloads(tester, 2);
    expect(service.downloadedPaths, ['a.txt', 'b.txt']);
  });

  testWidgets('selected file and folder both download from their menu', (
    tester,
  ) async {
    await show(tester);
    await swipe(tester, 'a.txt', 110);
    await tester.tap(find.text('folder'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('file-actions-folder')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<String>, '下载所选项目'));
    await tester.pumpAndSettle();
    await waitForDownloads(tester, 2);
    expect(service.downloadedPaths, ['a.txt', 'folder']);
  });

  testWidgets(
    'cached directory exposes explicit download-again instead of blocking refresh',
    (tester) async {
      await show(tester);
      Future<void> menu() async {
        await tester.tap(find.byKey(const ValueKey('file-actions-folder')));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(PopupMenuItem<String>, '下载文件夹'));
        await tester.pumpAndSettle();
      }

      await menu();
      await waitForDownloads(tester, 1);
      for (
        var i = 0;
        i < 200 && container.read(downloadCacheProvider).entries.isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(container.read(downloadCacheProvider).entries, isNotEmpty);
      for (
        var i = 0;
        i < 100 && find.byType(SnackBar).evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      ScaffoldMessenger.of(
        tester.element(find.byType(FileDepotScreen)),
      ).clearSnackBars();
      await tester.pumpAndSettle();
      await menu();
      for (var i = 0; i < 30 && find.text('重新下载').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(service.downloadedPaths, ['folder']);
      expect(find.text('重新下载'), findsOneWidget);
      await tester.tap(find.text('重新下载'));
      await tester.pumpAndSettle();
      await waitForDownloads(tester, 2);
      expect(service.downloadedPaths, ['folder', 'folder']);
    },
  );

  testWidgets('upload to another server stages every selected file', (
    tester,
  ) async {
    config.enableServerForTest(otherServer);
    await show(tester);
    await swipe(tester, 'a.txt', 110);
    await tester.tap(find.text('b.txt'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('file-actions-a.txt')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<String>, '上传到服务器'));
    await tester.pumpAndSettle();
    for (
      var attempt = 0;
      attempt < 200 &&
          container.read(pendingUploadProvider).filePaths.length != 2;
      attempt++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(container.read(pendingUploadProvider).filePaths.length, 2);
    expect(service.downloadedPaths, ['a.txt', 'b.txt']);
    await tester.pump(const Duration(minutes: 5));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('upload batch aborts instead of staging a partial selection', (
    tester,
  ) async {
    config.enableServerForTest(otherServer);
    service.failedDownloads.add('b.txt');
    await show(tester);
    await swipe(tester, 'a.txt', 110);
    await tester.tap(find.text('b.txt'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('file-actions-b.txt')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<String>, '上传到服务器'));
    await tester.pumpAndSettle();
    await waitForDownloads(tester, 2, drainTimers: false);
    expect(container.read(pendingUploadProvider).filePaths, isEmpty);
    await tester.pump();
    expect(find.textContaining('本次没有添加任何文件上传'), findsOneWidget);
    await tester.pump(const Duration(minutes: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('move menu attempts every selected item even after a failure', (
    tester,
  ) async {
    service.failedMoves.add('b.txt');
    await show(tester);
    await swipe(tester, 'a.txt', 110);
    await tester.tap(find.text('b.txt'));
    await tester.tap(find.text('c.txt'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('file-actions-a.txt')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<String>, '移动到文件夹'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byTooltip('移动到此处'),
      ),
    );
    await tester.pumpAndSettle();
    expect(service.moveAttempts, ['a.txt', 'b.txt', 'c.txt']);
    expect(selected(tester, 'b.txt'), isTrue);
    expect(find.text('a.txt'), findsNothing);
    expect(find.text('c.txt'), findsNothing);
    expect(find.text('已移动 2 项，1 项移动失败'), findsOneWidget);
  });

  testWidgets('delete confirms and deletes all selected items', (tester) async {
    await show(tester);
    await swipe(tester, 'a.txt', 110);
    await tester.tap(find.text('b.txt'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('file-actions-a.txt')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<String>, '删除'));
    await tester.pumpAndSettle();
    expect(find.text('确定删除选中的 2 项吗？此操作无法撤销。'), findsOneWidget);
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('删除')),
    );
    await tester.pumpAndSettle();
    expect(service.deletedPaths, ['a.txt', 'b.txt']);
    expect(find.text('a.txt'), findsNothing);
    expect(find.text('b.txt'), findsNothing);
  });

  testWidgets('failed batch delete retains the failed item and its selection', (
    tester,
  ) async {
    service.failedDeletes.add('b.txt');
    await show(tester);
    await swipe(tester, 'a.txt', 110);
    await tester.tap(find.text('b.txt'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('file-actions-b.txt')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<String>, '删除'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('删除')),
    );
    await tester.pumpAndSettle();
    expect(service.deletedPaths, ['a.txt', 'b.txt']);
    expect(find.text('a.txt'), findsNothing);
    expect(selected(tester, 'b.txt'), isTrue);
    expect(find.text('已删除 1 项，1 项删除失败'), findsOneWidget);
  });

  testWidgets('rename still targets only the menu item', (tester) async {
    await show(tester);
    await swipe(tester, 'a.txt', 110);
    await tester.tap(find.text('b.txt'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('file-actions-b.txt')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<String>, '重命名'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'b.txt',
    );
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('取消')),
    );
    await tester.pumpAndSettle();
  });

  testWidgets(
    'a normal tap previews text but taps in selection mode never open it',
    (tester) async {
      await show(tester);
      await tester.tap(find.text('a.txt'));
      await tester.pumpAndSettle();
      expect(find.byType(FilePreviewScreen), findsOneWidget);
      expect(find.text('preview text'), findsOneWidget);
      expect(service.previewPaths, ['a.txt']);
      Navigator.of(tester.element(find.byType(FilePreviewScreen))).pop();
      await tester.pumpAndSettle();
      await swipe(tester, 'b.txt', 110);
      await tester.tap(find.text('c.txt'));
      await tester.pumpAndSettle();
      expect(find.byType(FilePreviewScreen), findsNothing);
      expect(service.previewPaths, ['a.txt']);
      expect(selected(tester, 'c.txt'), isTrue);
    },
  );

  testWidgets('previewing a file in a folder uses its full remote path', (
    tester,
  ) async {
    service.includeNestedFile = true;
    await show(tester);
    await tester.tap(find.text('folder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('nested.txt'));
    await tester.pumpAndSettle();
    expect(find.byType(FilePreviewScreen), findsOneWidget);
    expect(service.previewPaths, ['folder/nested.txt']);
  });

  testWidgets(
    'swipe starts selection, taps toggle and last deselection restores opening',
    (tester) async {
      await show(tester);
      await swipe(tester, 'a.txt', 110);
      expect(selected(tester, 'a.txt'), isTrue);
      expect(selected(tester, 'b.txt'), isFalse);

      await tester.tap(find.text('c.txt'));
      await tester.pumpAndSettle();
      expect(selected(tester, 'c.txt'), isTrue);
      await tester.tap(find.text('c.txt'));
      await tester.pumpAndSettle();
      expect(selected(tester, 'c.txt'), isFalse);
      await tester.tap(find.text('a.txt'));
      await tester.pumpAndSettle();
      expect(selected(tester, 'a.txt'), isFalse);

      await tester.tap(find.text('folder'));
      await tester.pumpAndSettle();
      expect(container.read(fileListProvider).currentPath, 'folder');
    },
  );

  testWidgets(
    'left and right swipes select inclusive ranges from the last endpoint',
    (tester) async {
      await show(tester);
      await swipe(tester, 'b.txt', -110);
      expect(selected(tester, 'b.txt'), isTrue);
      await swipe(tester, 'folder', 110);
      for (final name in ['b.txt', 'c.txt', 'd.txt', 'folder']) {
        expect(selected(tester, name), isTrue, reason: name);
      }
      expect(selected(tester, 'a.txt'), isFalse);
      expect(container.read(fileListProvider).currentPath, isEmpty);
      await swipe(tester, 'a.txt', -110);
      expect(selected(tester, 'a.txt'), isTrue);
      expect(container.read(fileListProvider).currentPath, isEmpty);
    },
  );

  testWidgets(
    'deselecting the last anchor falls back to the remaining selection',
    (tester) async {
      await show(tester);
      await swipe(tester, 'a.txt', 110);
      await tester.tap(find.text('d.txt'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('d.txt'));
      await tester.pumpAndSettle();
      await swipe(tester, 'c.txt', -110);
      for (final name in ['a.txt', 'b.txt', 'c.txt']) {
        expect(selected(tester, name), isTrue, reason: name);
      }
      expect(selected(tester, 'd.txt'), isFalse);
    },
  );

  testWidgets('a newly tapped selection becomes the next swipe anchor', (
    tester,
  ) async {
    await show(tester);
    await swipe(tester, 'a.txt', 110);
    await tester.tap(find.text('d.txt'));
    await tester.pumpAndSettle();
    await swipe(tester, 'b.txt', -110);
    for (final name in ['a.txt', 'b.txt', 'c.txt', 'd.txt']) {
      expect(selected(tester, name), isTrue, reason: name);
    }
    expect(selected(tester, 'folder'), isFalse);
  });

  testWidgets('horizontal swipes visibly move and spring the file row back', (
    tester,
  ) async {
    await show(tester);
    final row = find.byKey(const ValueKey('file-row-b.txt'));
    final initialX = tester.getTopLeft(row).dx;
    for (final dx in [100.0, -100.0]) {
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('b.txt')),
      );
      await gesture.moveBy(Offset(dx, 0));
      await tester.pump();
      final draggedX = tester.getTopLeft(row).dx;
      if (dx > 0) {
        expect(draggedX, greaterThan(initialX + 10));
      } else {
        expect(draggedX, lessThan(initialX - 10));
      }
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.getTopLeft(row).dx, isNot(initialX));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(row).dx, closeTo(initialX, 0.01));
    }
    expect(selected(tester, 'b.txt'), isTrue);
  });

  testWidgets('selecting multiple files never inserts a new list row', (
    tester,
  ) async {
    await show(tester);
    final initialY = tester.getTopLeft(find.text('folder')).dy;
    await swipe(tester, 'b.txt', 110);
    await tester.tap(find.text('c.txt'));
    await tester.pumpAndSettle();
    expect(find.text('全选'), findsNothing);
    expect(find.byIcon(Icons.select_all), findsNothing);
    expect(tester.getTopLeft(find.text('folder')).dy, closeTo(initialY, 0.01));
  });

  testWidgets('Back clears selection without leaving the file screen', (
    tester,
  ) async {
    await show(tester);
    await swipe(tester, 'a.txt', 110);
    await tester.tap(find.text('b.txt'));
    await tester.pumpAndSettle();
    expect(selected(tester, 'b.txt'), isTrue);
    await Navigator.of(tester.element(find.byType(FileDepotScreen))).maybePop();
    await tester.pumpAndSettle();
    expect(find.byType(FileDepotScreen), findsOneWidget);
    expect(selected(tester, 'a.txt'), isFalse);
    expect(selected(tester, 'b.txt'), isFalse);
  });

  testWidgets(
    'storage usage and its delete button stay in the app bar on mobile',
    (tester) async {
      await show(
        tester,
        size: const Size(412, 860),
        platform: TargetPlatform.android,
      );
      expect(tester.takeException(), isNull);
      final storage = find.byType(StorageUsageWidget);
      expect(storage, findsOneWidget);
      expect(
        find.ancestor(of: storage, matching: find.byType(AppBar)),
        findsOneWidget,
      );
      expect(
        find.ancestor(of: storage, matching: find.byType(FittedBox)),
        findsNothing,
      );
    },
  );

  testWidgets('file search expands to the server selector and filters files', (
    tester,
  ) async {
    await show(
      tester,
      size: const Size(412, 860),
      platform: TargetPlatform.android,
    );
    final searchButton = find.byKey(const ValueKey('file-search-button'));
    final serverButton = find.byKey(const ValueKey('file-server-selector'));
    final appBarRect = tester.getRect(find.byType(AppBar));
    expect(tester.getCenter(searchButton).dx, closeTo(appBarRect.center.dx, 1));
    expect(
      tester.getRect(searchButton).right,
      lessThanOrEqualTo(tester.getRect(serverButton).left),
    );

    await tester.tap(searchButton);
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('file-search-field'));
    expect(field, findsOneWidget);
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    final searchRect = tester.getRect(
      find.byKey(const ValueKey('file-search-box')),
    );
    final serverRect = tester.getRect(serverButton);
    expect(searchRect.left, lessThan(serverRect.left));
    expect(searchRect.right, lessThanOrEqualTo(serverRect.left));
    expect(serverRect.left - searchRect.right, lessThanOrEqualTo(24));

    await tester.enterText(field, 'B.TXT');
    await tester.pumpAndSettle();
    expect(find.text('b.txt'), findsOneWidget);
    expect(find.text('a.txt'), findsNothing);
    expect(find.text('folder'), findsNothing);

    await tester.enterText(field, 'no-such-file');
    await tester.pumpAndSettle();
    expect(find.text('没有找到匹配的文件'), findsOneWidget);

    await tester.enterText(field, 'b');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('清空搜索'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    expect(find.text('a.txt'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭搜索'));
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    expect(searchButton, findsOneWidget);
  });

  testWidgets('Back closes file search before leaving the screen', (
    tester,
  ) async {
    await show(tester);
    await tester.tap(find.byKey(const ValueKey('file-search-button')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('file-search-field')),
      'b',
    );
    await tester.pumpAndSettle();
    await Navigator.of(tester.element(find.byType(FileDepotScreen))).maybePop();
    await tester.pumpAndSettle();
    expect(find.byType(FileDepotScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('file-search-field')), findsNothing);
    expect(find.byKey(const ValueKey('file-search-button')), findsOneWidget);
    expect(find.text('a.txt'), findsOneWidget);
  });

  testWidgets('an inactive file tab does not consume Back', (tester) async {
    await show(tester, isActive: false);
    await swipe(tester, 'a.txt', 110);
    await Navigator.of(tester.element(find.byType(FileDepotScreen))).maybePop();
    await tester.pumpAndSettle();
    expect(selected(tester, 'a.txt'), isTrue);
  });

  testWidgets('the checkbox is gone and selection highlights the entire row', (
    tester,
  ) async {
    await show(tester);
    expect(find.byType(Checkbox), findsNothing);
    expect(rowColor(tester, 'b.txt'), Colors.transparent);
    final colors = Theme.of(tester.element(find.text('b.txt'))).colorScheme;
    await swipe(tester, 'b.txt', 110);
    expect(rowColor(tester, 'b.txt'), colors.primaryContainer);
    final row = find.byKey(const ValueKey('file-row-b.txt'));
    final list = find.byType(ListView).first;
    final decoration = tester.widget<AnimatedContainer>(row).decoration;
    expect((decoration! as BoxDecoration).borderRadius, isNull);
    expect(
      tester.getTopLeft(row).dx,
      closeTo(tester.getTopLeft(list).dx, 0.01),
    );
    expect(
      tester.getSize(row).width,
      closeTo(tester.getSize(list).width, 0.01),
    );
    expect(rowColor(tester, 'c.txt'), Colors.transparent);
    await tester.tap(find.text('b.txt'));
    await tester.pumpAndSettle();
    expect(rowColor(tester, 'b.txt'), Colors.transparent);
  });

  testWidgets(
    'long press establishes selection and clearing restores tapping',
    (tester) async {
      await show(tester);
      await tester.longPress(find.text('b.txt'));
      await tester.pumpAndSettle();
      expect(selected(tester, 'b.txt'), isTrue);
      await swipe(tester, 'd.txt', 110);
      expect(selected(tester, 'c.txt'), isTrue);
      await tester.tap(find.byTooltip('清除选择'));
      await tester.pumpAndSettle();
      for (final name in ['a.txt', 'b.txt', 'c.txt', 'd.txt', 'folder']) {
        expect(selected(tester, name), isFalse);
      }
      await tester.tap(find.text('folder'));
      await tester.pumpAndSettle();
      expect(container.read(fileListProvider).currentPath, 'folder');
    },
  );

  testWidgets(
    'desktop Ctrl/Cmd click and Shift click still allow mouse multi-select',
    (tester) async {
      await show(tester);
      final modifier = Platform.isMacOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(modifier);
      try {
        await tester.tap(find.text('b.txt'));
      } finally {
        await tester.sendKeyUpEvent(modifier);
      }
      await tester.pumpAndSettle();
      expect(selected(tester, 'b.txt'), isTrue);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      try {
        await tester.tap(find.text('folder'));
      } finally {
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      }
      await tester.pumpAndSettle();
      for (final name in ['b.txt', 'c.txt', 'd.txt', 'folder']) {
        expect(selected(tester, name), isTrue, reason: name);
      }
      expect(container.read(fileListProvider).currentPath, isEmpty);
    },
  );

  testWidgets('a tiny horizontal movement does not select a file', (
    tester,
  ) async {
    await show(tester);
    await swipe(tester, 'b.txt', 25);
    expect(selected(tester, 'b.txt'), isFalse);
  });

  testWidgets(
    'Windows mouse long hold enters selection without fetching remote content',
    (tester) async {
      await show(tester, platform: TargetPlatform.windows);
      await tester.longPress(find.text('b.txt'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(selected(tester, 'b.txt'), isTrue);
      expect(service.downloadedPaths, isEmpty);
    },
  );

  testWidgets(
    'Windows short left-button vertical swipe scrolls without downloading or dragging',
    (tester) async {
      service.includeManyFiles = true;
      await show(
        tester,
        size: const Size(560, 570),
        platform: TargetPlatform.windows,
      );
      final scroll = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      final before = scroll.position.pixels;
      final start = tester.getCenter(find.text('a.txt'));
      final gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(0, -90));
      await tester.pump(const Duration(milliseconds: 70));
      await gesture.moveBy(const Offset(0, -100));
      await tester.pump(const Duration(milliseconds: 70));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(scroll.position.pixels, greaterThan(before + 50));
      expect(service.downloadedPaths, isEmpty);
      expect(container.read(downloadStateProvider).isDownloading, isFalse);
    },
  );

  testWidgets(
    'native Windows drag also leaves short mouse swipes to the list',
    (tester) async {
      if (!Platform.isWindows) return;
      // Flutter's widget-test default target is not necessarily Windows,
      // even when the host OS is Windows and ThemeData specifies Windows.
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      service.includeManyFiles = true;
      enableNativeWindowsDrag();
      await show(
        tester,
        size: const Size(560, 570),
        platform: TargetPlatform.windows,
      );
      // Prime the native plugin's pointer-kind detector. Otherwise its
      // touch-to-mouse rebuild can replace the row during the first gesture.
      await tester.tapAt(const Offset(2, 2), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      final scroll = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('a.txt')),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(0, -90));
      await tester.pump(const Duration(milliseconds: 70));
      await gesture.moveBy(const Offset(0, -100));
      await tester.pump(const Duration(milliseconds: 70));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(scroll.position.pixels, greaterThan(50));
      expect(service.downloadedPaths, isEmpty);
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets('mouse dragging does not trigger touch swipe selection', (
    tester,
  ) async {
    await show(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('b.txt')),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(110, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(selected(tester, 'b.txt'), isFalse);
  });
}
