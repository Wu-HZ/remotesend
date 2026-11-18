import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/l10n/app_localizations.dart';
import 'package:remote_send/models/app_config.dart';
import 'package:remote_send/models/server_config.dart';
import 'package:remote_send/providers/camera_capture_provider.dart';
import 'package:remote_send/providers/config_provider.dart';
import 'package:remote_send/providers/download_path_provider.dart';
import 'package:remote_send/providers/webdav_provider.dart';
import 'package:remote_send/screens/file_depot_screen.dart';
import 'package:remote_send/screens/file_preview_screen.dart';
import 'package:remote_send/services/config_service.dart';
import 'package:remote_send/services/webdav_exceptions.dart';
import 'package:remote_send/services/webdav_service.dart';

class _Config extends ConfigNotifier {
  _Config(AppConfig config) : super(ConfigService()) {
    state = AsyncData(config);
  }
}

class _Connected extends ConnectionNotifier {
  _Connected(super.service) {
    state = const ConnectionStatus(state: WebDavConnectionState.connected);
  }
}

class _Files extends WebDavService {
  final previewPaths = <String>[];
  bool includeNestedFile = false;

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
      for (final name in ['a.txt', 'b.txt', 'c.txt', 'd.txt', 'folder'])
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
  late _Files service;
  final server = ServerConfig(
    id: 'files',
    name: 'Files',
    serverUrl: 'https://example.invalid/dav',
    username: 'user',
    password: 'pass',
    createdAt: DateTime(2026),
  );

  setUp(() {
    service = _Files();
    container = ProviderContainer(
      overrides: [
        configProvider.overrideWith(
          (ref) => _Config(
            AppConfig(servers: [server], activeFilesServerId: server.id),
          ),
        ),
        cameraSupportedProvider.overrideWithValue(false),
        webDavFilesServiceProvider.overrideWithValue(service),
        downloadSourceServiceProvider.overrideWithValue((server) => service),
        filesConnectionStatusProvider.overrideWith(
          (ref) => _Connected(service),
        ),
      ],
    );
  });
  tearDown(() => container.dispose());

  Future<void> show(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1100, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: FileDepotScreen(),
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

  testWidgets('the checkbox is gone and selection highlights the entire row', (
    tester,
  ) async {
    await show(tester);
    expect(find.byType(Checkbox), findsNothing);
    expect(rowColor(tester, 'b.txt'), Colors.transparent);
    final colors = Theme.of(tester.element(find.text('b.txt'))).colorScheme;
    await swipe(tester, 'b.txt', 110);
    expect(rowColor(tester, 'b.txt'), colors.primaryContainer);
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
