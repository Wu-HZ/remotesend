import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:remote_send/l10n/app_localizations.dart';
import 'package:remote_send/models/app_config.dart';
import 'package:remote_send/models/server_config.dart';
import 'package:remote_send/providers/camera_capture_provider.dart';
import 'package:remote_send/providers/config_provider.dart';
import 'package:remote_send/providers/download_path_provider.dart';
import 'package:remote_send/providers/upload_queue_provider.dart';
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

class _Files extends WebDavService {
  final uploadedPaths = <String>[];
  final createdDirectories = <String>[];

  @override
  Future<WebDavResult<List<RemoteFile>>> listFiles([String? subPath]) async {
    final children = switch (subPath) {
      null || '' => ['reports'],
      'reports' => ['2026'],
      _ => <String>[],
    };
    return WebDavResult.success([
      for (final name in children)
        RemoteFile(
          name: name,
          path:
              '/RemoteSend/Files/${subPath == null || subPath.isEmpty ? '' : '$subPath/'}$name',
          size: 0,
          modifiedTime: DateTime.utc(2026),
          isDirectory: true,
        ),
    ]);
  }

  @override
  Future<WebDavResult<bool>> createRemoteDirectory(String remotePath) async {
    createdDirectories.add(remotePath);
    return const WebDavResult.success(true);
  }

  @override
  Future<WebDavResult<bool>> uploadFileToPath(
    String localPath,
    String remotePath, {
    void Function(double progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    uploadedPaths.add(remotePath);
    return const WebDavResult.success(true);
  }
}

class _Picker extends FilePicker {
  String? filePath;
  String? folderPath;
  Completer<FilePickerResult?>? fileResult;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async =>
      fileResult?.future ??
      FilePickerResult([
        PlatformFile(name: p.basename(filePath!), size: 3, path: filePath),
      ]);

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    bool lockParentWindow = false,
    String? initialDirectory,
  }) async => folderPath;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late File file;
  late Directory folder;
  late _Files service;
  late _Picker picker;
  late ProviderContainer container;
  final server = ServerConfig(
    id: 'files',
    name: 'Files',
    serverUrl: 'https://example.invalid/dav',
    username: 'user',
    password: 'pass',
    createdAt: DateTime(2026),
  );

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('file_depot_upload_');
    file = File(p.join(temp.path, 'note.txt'));
    await file.writeAsString('new');
    folder = Directory(p.join(temp.path, 'photos'));
    await Directory(p.join(folder.path, 'summer')).create(recursive: true);
    await File(p.join(folder.path, 'summer', 'image.jpg')).writeAsString('new');
    service = _Files();
    picker = _Picker()
      ..filePath = file.path
      ..folderPath = folder.path;
    FilePicker.platform = picker;
    container = ProviderContainer(
      overrides: [
        configProvider.overrideWith(
          (ref) => _Config(
            AppConfig(
              servers: [server],
              activeFilesServerId: server.id,
              autoClearTransferHistory: false,
            ),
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

  tearDown(() async {
    container.dispose();
    await temp.delete(recursive: true);
  });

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

  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    for (var i = 0; !done() && i < 100; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(done(), isTrue);
  }

  testWidgets(
    'uploading files at the root or two levels deep keeps the viewed path',
    (tester) async {
      await show(tester);
      await tester.tap(find.byIcon(Icons.insert_drive_file));
      await waitFor(tester, () => service.uploadedPaths.length == 1);
      expect(service.uploadedPaths.single, '/RemoteSend/Files/note.txt');

      await tester.tap(find.text('reports'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2026'));
      await tester.pumpAndSettle();
      expect(container.read(fileListProvider).currentPath, 'reports/2026');

      await tester.tap(find.byIcon(Icons.insert_drive_file));
      await waitFor(tester, () => service.uploadedPaths.length == 2);
      expect(
        service.uploadedPaths.last,
        '/RemoteSend/Files/reports/2026/note.txt',
      );
      expect(
        container.read(uploadQueueProvider).items.last.remotePath,
        '/RemoteSend/Files/reports/2026/note.txt',
      );
    },
  );

  testWidgets(
    'folder uploads keep both the viewed folder and local structure',
    (tester) async {
      await show(tester);
      await tester.tap(find.text('reports'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('文件夹'));
      await waitFor(tester, () => service.uploadedPaths.isNotEmpty);
      expect(
        service.createdDirectories,
        containsAll([
          '/RemoteSend/Files/reports/photos',
          '/RemoteSend/Files/reports/photos/summer',
        ]),
      );
      expect(
        service.uploadedPaths.single,
        '/RemoteSend/Files/reports/photos/summer/image.jpg',
      );
    },
  );

  testWidgets('the upload target is fixed when the file picker opens', (
    tester,
  ) async {
    await show(tester);
    picker.fileResult = Completer<FilePickerResult?>();
    await tester.tap(find.byIcon(Icons.insert_drive_file));
    await container.read(fileListProvider.notifier).navigateToFolder('reports');
    picker.fileResult!.complete(
      FilePickerResult([
        PlatformFile(name: 'note.txt', size: 3, path: file.path),
      ]),
    );
    await waitFor(tester, () => service.uploadedPaths.isNotEmpty);
    expect(service.uploadedPaths.single, '/RemoteSend/Files/note.txt');
  });
}
