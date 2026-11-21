import 'package:flutter/material.dart';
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

class _Move {
  const _Move(this.source, this.destination, this.isDirectory);
  final String source;
  final String destination;
  final bool isDirectory;
}

class _Files extends WebDavService {
  final moves = <_Move>[];
  @override
  Future<WebDavResult<List<RemoteFile>>> listFiles([String? subPath]) async {
    final names = subPath == 'sub'
        ? ['inside.txt', 'second.txt', 'target']
        : ['a.txt', 'b.txt', 'target', 'sub'];
    return WebDavResult.success([
      for (final name in names)
        RemoteFile(
          name: name,
          path:
              '/RemoteSend/Files/${subPath == null || subPath.isEmpty ? '' : '$subPath/'}$name',
          size: 1,
          isDirectory: name == 'target' || name == 'sub',
        ),
    ]);
  }

  @override
  Future<WebDavResult<bool>> moveFile(
    String remoteName,
    String destinationPath, {
    bool isDirectory = false,
  }) async {
    moves.add(_Move(remoteName, destinationPath, isDirectory));
    return const WebDavResult.success(true);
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
        windowsNativeDragAndDropSupportedProvider.overrideWithValue(false),
        webDavFilesServiceProvider.overrideWithValue(service),
        filesConnectionStatusProvider.overrideWith(
          (ref) => _Connected(service),
        ),
      ],
    );
  });
  tearDown(() => container.dispose());

  Future<void> show(WidgetTester tester) async {
    tester.view.physicalSize = const Size(412, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const FileDepotScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> dragTo(WidgetTester tester, String source, String target) async {
    final from = tester.getCenter(find.text(source));
    final to = tester.getCenter(find.text(target));
    final gesture = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 650));
    await gesture.moveTo(to);
    await tester.pump(const Duration(milliseconds: 150));
    await gesture.up();
    await tester.pumpAndSettle();
  }

  bool selected(WidgetTester tester, String name) => tester
      .widget<ListTile>(
        find.ancestor(of: find.text(name), matching: find.byType(ListTile)),
      )
      .selected;

  testWidgets('holding a file then dragging onto a folder moves it', (
    tester,
  ) async {
    await show(tester);
    expect(find.byType(LongPressDraggable<RemoteFile>), findsWidgets);
    await dragTo(tester, 'a.txt', 'target');
    expect(service.moves, hasLength(1));
    expect(service.moves.single.source, 'a.txt');
    expect(service.moves.single.destination, 'target');
    expect(service.moves.single.isDirectory, isFalse);
  });

  testWidgets('a valid mobile drop target is visibly highlighted', (
    tester,
  ) async {
    await show(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('a.txt')),
    );
    await tester.pump(const Duration(milliseconds: 650));
    await gesture.moveTo(tester.getCenter(find.text('target')));
    await tester.pump(const Duration(milliseconds: 200));
    final dropTarget = find.ancestor(
      of: find.text('target'),
      matching: find.byType(DragTarget<RemoteFile>),
    );
    final highlighted = tester.widget<AnimatedContainer>(
      find
          .descendant(of: dropTarget, matching: find.byType(AnimatedContainer))
          .first,
    );
    final color = (highlighted.decoration! as BoxDecoration).color;
    expect(
      color,
      Theme.of(
        tester.element(dropTarget),
      ).colorScheme.primaryContainer.withAlpha(180),
    );
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('dragging a selected file also moves the rest of the selection', (
    tester,
  ) async {
    await show(tester);
    await tester.drag(find.text('a.txt'), const Offset(110, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('b.txt'));
    await tester.pumpAndSettle();
    expect(selected(tester, 'a.txt'), isTrue);
    expect(selected(tester, 'b.txt'), isTrue);
    await dragTo(tester, 'a.txt', 'target');
    expect(service.moves.map((move) => move.source), ['a.txt', 'b.txt']);
    expect(service.moves.every((move) => move.destination == 'target'), isTrue);
  });

  testWidgets('holding a file without moving keeps selection mode working', (
    tester,
  ) async {
    await show(tester);
    await tester.longPress(find.text('a.txt'));
    await tester.pumpAndSettle();
    expect(selected(tester, 'a.txt'), isTrue);
    expect(service.moves, isEmpty);
    await tester.tap(find.text('b.txt'));
    await tester.pumpAndSettle();
    expect(selected(tester, 'b.txt'), isTrue);
  });

  testWidgets('dragging to the parent row moves a file out of a subfolder', (
    tester,
  ) async {
    await show(tester);
    await tester.tap(find.text('sub'));
    await tester.pumpAndSettle();
    expect(container.read(fileListProvider).currentPath, 'sub');
    await dragTo(tester, 'inside.txt', '..');
    expect(service.moves, hasLength(1));
    expect(service.moves.single.source, 'sub/inside.txt');
    expect(service.moves.single.destination, isEmpty);
  });

  testWidgets('moving a folder preserves its directory flag', (tester) async {
    await show(tester);
    await dragTo(tester, 'sub', 'target');
    expect(service.moves, hasLength(1));
    expect(service.moves.single.source, 'sub');
    expect(service.moves.single.destination, 'target');
    expect(service.moves.single.isDirectory, isTrue);
  });

  testWidgets('a folder cannot be dropped onto itself', (tester) async {
    await show(tester);
    await dragTo(tester, 'sub', 'sub');
    expect(service.moves, isEmpty);
  });
}
