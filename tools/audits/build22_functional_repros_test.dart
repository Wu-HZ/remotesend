// Explicit functional-audit reproductions, NOT release acceptance tests.
// A passing case means a KNOWN WRONG OUTCOME was reproduced, not fixed.
// Run: flutter test tools/audits/build22_functional_repros_test.dart
// After a fix, convert the corresponding case into a correct-behavior test/ test.
// No real config, clipboard, vault, account, or server is used.
// ignore_for_file: avoid_print, invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
// AUDIT ONLY: asserts the observed faulty behavior of the current implementation.
// Not an acceptance/regression suite; kept outside tracked test/ intentionally.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:remote_send/models/app_config.dart';
import 'package:remote_send/models/gotify_models.dart';
import 'package:remote_send/models/clipboard_sync.dart';
import 'package:remote_send/providers/clipboard_sync_provider.dart';
import 'package:remote_send/services/clipboard_sync_platform.dart';
import 'package:remote_send/models/server_config.dart';
import 'package:remote_send/models/text_message.dart';
import 'package:remote_send/models/upload_queue.dart';
import 'package:remote_send/providers/config_provider.dart';
import 'package:remote_send/providers/message_history_provider.dart';
import 'package:remote_send/providers/webdav_provider.dart';
import 'package:remote_send/providers/gotify_provider.dart';
import 'package:remote_send/providers/upload_queue_provider.dart';
import 'package:remote_send/providers/download_state_provider.dart';
import 'package:remote_send/providers/download_cache_provider.dart';
import 'package:remote_send/services/config_service.dart';
import 'package:remote_send/services/webdav_exceptions.dart';
import 'package:remote_send/services/webdav_service.dart';

const fail = WebDavConnectionException(message: 'synthetic read failure');
final a = ServerConfig(
  id: 'a',
  name: 'A',
  serverUrl: 'https://a.invalid',
  username: 'u',
  password: 'p',
  createdAt: DateTime(2026),
);
final b = a.copyWith(id: 'b', name: 'B', serverUrl: 'https://b.invalid');

class RealHttp extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..findProxy = (_) => 'DIRECT';
}

class Store extends ConfigService {
  bool saveResult = true;
  @override
  Future<bool> saveConfig(AppConfig c) async => saveResult;
}

class RacingStore extends Store {
  final calls = <Completer<bool>>[];
  @override
  Future<bool> saveConfig(AppConfig c) {
    final p = Completer<bool>();
    calls.add(p);
    return p.future;
  }
}

class Config extends ConfigNotifier {
  Config(AppConfig c, Store store) : super(store) {
    state = AsyncData(c);
  }
}

class Notifications extends GotifyNotifier {
  Notifications(Ref ref) : super(GotifyConfig(), ref);
  final servers = <String>[];
  Completer<bool>? gate;
  @override
  Future<void> start() async {}
  @override
  Future<bool> publishTextChanged({
    required ServerConfig server,
    required String date,
    String? newMessageId,
  }) async => true;
  @override
  Future<bool> publishFileReady({
    required ServerConfig server,
    required String remotePath,
    required String fileName,
    required int fileSize,
  }) async {
    servers.add(server.id);
    return gate == null ? true : await gate!.future;
  }
}

class UploadService extends WebDavService {
  String bound = 'a';
  final destinations = <String>[];
  final uploads = <Completer<WebDavResult<bool>>>[];
  final directories = <String>[];
  @override
  Future<WebDavResult<bool>> uploadFileToPath(
    String path,
    String remote, {
    void Function(double)? onProgress,
    CancelToken? cancelToken,
  }) {
    destinations.add(bound);
    final c = Completer<WebDavResult<bool>>();
    uploads.add(c);
    return c.future;
  }

  @override
  Future<WebDavResult<bool>> createRemoteDirectory(String p) async {
    directories.add(p);
    return const WebDavResult.success(true);
  }

  @override
  Future<WebDavResult<List<RemoteFile>>> listFiles([String? p]) async =>
      const WebDavResult.success([]);
}

class MessageService extends WebDavService {
  String disk = jsonEncode([message('old')]);
  bool readFails = false;
  final pending = <String, Completer<WebDavResult<String>>>{};
  @override
  Future<WebDavResult<String>> readMessagesFile(String date) async {
    if (pending.containsKey(date)) return pending[date]!.future;
    return readFails
        ? const WebDavResult.failure(fail)
        : WebDavResult.success(disk);
  }

  @override
  Future<WebDavResult<bool>> writeMessagesFile(
    String date,
    String content,
  ) async {
    disk = content;
    return const WebDavResult.success(true);
  }

  @override
  Future<WebDavResult<List<String>>> listMessageDates() async =>
      const WebDavResult.success([]);
}

Map<String, dynamic> message(String id) => TextMessage(
  id: id,
  content: id,
  senderName: 'synthetic sender',
  isLocal: false,
  timestamp: DateTime(2026),
).toJson();

class Vault extends ClipboardSyncPlatform {
  Vault(this.saved);
  ClipboardSyncConfig saved;
  int stops = 0;
  @override
  Future<ClipboardSyncConfig?> load() async => saved;
  @override
  Future<void> save(ClipboardSyncConfig value) async {
    saved = value;
  }

  @override
  Future<ClipboardSyncStatus> status() async =>
      const ClipboardSyncStatus(phase: 'waiting');
  @override
  Stream<ClipboardSyncStatus> get statuses => const Stream.empty();
  @override
  Future<void> stopAndroid() async {
    stops++;
  }
}

class DownloadService extends WebDavService {
  final files = <Completer<WebDavResult<bool>>>[];
  final folder = Completer<WebDavResult<int>>();
  void Function(String, int, int, int, int)? progress;
  @override
  Future<WebDavResult<bool>> downloadFile(
    String remote,
    String local, {
    void Function(int, int)? onProgress,
    CancelToken? cancelToken,
  }) {
    final c = Completer<WebDavResult<bool>>();
    files.add(c);
    return c.future;
  }

  @override
  Future<WebDavResult<int>> downloadFolder(
    String remote,
    String local, {
    void Function(List<RemoteFileInfo>)? onFilesCollected,
    void Function(String, int, int, int, int)? onProgress,
  }) {
    progress = onProgress;
    onFilesCollected?.call([
      RemoteFileInfo(
        remotePath: '$remote/one.txt',
        relativePath: 'one.txt',
        fileName: 'one.txt',
        fileSize: 3,
      ),
      RemoteFileInfo(
        remotePath: '$remote/two.txt',
        relativePath: 'two.txt',
        fileName: 'two.txt',
        fileSize: 3,
      ),
    ]);
    return folder.future;
  }
}

Future<void> until(bool Function() predicate) async {
  for (var i = 0; i < 100 && !predicate(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
  expect(predicate(), true);
}

void note(String id, Map<String, Object?> values) {
  print('AUDIT_OBSERVED ${jsonEncode({'id': id, ...values})}');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late Store store;
  late Config config;
  late ProviderContainer container;
  late Notifications notifications;
  late UploadService upload;
  late MessageService messages;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    temp = await Directory.systemTemp.createTemp('rs_functional_audit_');
    store = Store();
    config = Config(
      AppConfig(
        servers: [a, b],
        activeTextServerId: a.id,
        activeFilesServerId: a.id,
        autoClearTransferHistory: false,
      ),
      store,
    );
    upload = UploadService();
    messages = MessageService();
    container = ProviderContainer(
      overrides: [
        configProvider.overrideWith((ref) => config),
        webDavTextServiceProvider.overrideWithValue(messages),
        webDavFilesServiceProvider.overrideWith((ref) {
          upload.bound = ref.read(activeFilesServerProvider)!.id;
          ref.listen<ServerConfig?>(activeFilesServerProvider, (_, next) {
            upload.bound = next?.id ?? 'none';
          });
          return upload;
        }),
        gotifyProvider.overrideWith(
          (ref) => notifications = Notifications(ref),
        ),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await temp.delete(recursive: true);
  });
  Future<String> file(String name) async {
    final f = File('${temp.path}/$name');
    await f.writeAsString('fixture');
    return f.path;
  }

  test('F01 read failure overwrites existing message history', () async {
    messages.readFails = true;
    final n = container.read(messageHistoryProvider.notifier);
    final success = await n.sendMessage('new');
    final content = jsonDecode(messages.disk) as List;
    expect(success, true);
    expect(content.length, 1);
    expect(content.single['content'], 'new');
    note('F01', {
      'readFailed': true,
      'sendReturnedSuccess': success,
      'originalHistoryLost': !content.any((m) => m['id'] == 'old'),
    });
  });
  test(
    'F01b deletion after read failure also overwrites history with empty array',
    () async {
      messages.readFails = true;
      final success = await container
          .read(messageHistoryProvider.notifier)
          .deleteMessages({'unrelated'});
      expect(success, true);
      expect(jsonDecode(messages.disk), isEmpty);
      note('F01b', {'deleteReturnedSuccess': success, 'historyNowEmpty': true});
    },
  );
  test('F02 concurrent successful sends lose one message', () async {
    final n = container.read(messageHistoryProvider.notifier);
    final result = await Future.wait([
      n.sendMessage('first'),
      n.sendMessage('second'),
    ]);
    final texts = (jsonDecode(messages.disk) as List)
        .map((e) => e['content'])
        .toList();
    expect(result, [true, true]);
    expect(texts.length, 2);
    expect(texts, contains('old'));
    expect(texts.where((t) => t == 'first' || t == 'second').length, 1);
    note('F02', {'bothSendsReportedSuccess': true, 'storedContents': texts});
  });
  test(
    'F03 late date A response replaces the already selected date B',
    () async {
      messages.pending['2026-01-01'] = Completer();
      messages.pending['2026-01-02'] = Completer();
      final n = container.read(messageHistoryProvider.notifier);
      container.read(selectedDateProvider.notifier).state = '2026-01-01';
      final first = n.loadMessagesForDate('2026-01-01');
      container.read(selectedDateProvider.notifier).state = '2026-01-02';
      final second = n.loadMessagesForDate('2026-01-02');
      messages.pending['2026-01-02']!.complete(
        WebDavResult.success(jsonEncode([message('date B')])),
      );
      await second;
      messages.pending['2026-01-01']!.complete(
        WebDavResult.success(jsonEncode([message('date A')])),
      );
      await first;
      expect(container.read(selectedDateProvider), '2026-01-02');
      expect(
        container.read(messageHistoryProvider).messages.single.content,
        'date A',
      );
      note('F03', {'selected': '2026-01-02', 'displayed': 'date A'});
    },
  );
  test(
    'F04 manual upload queue moves to new server and publishes wrong source notification',
    () async {
      final n = container.read(uploadQueueProvider.notifier);
      await n.addFiles([await file('one.txt'), await file('two.txt')]);
      await until(() => upload.uploads.length == 1);
      await config.switchFilesServer('b');
      upload.uploads[0].complete(const WebDavResult.success(true));
      await until(() => upload.uploads.length == 2);
      expect(upload.destinations, ['a', 'b']);
      expect(notifications.servers.first, 'b');
      upload.uploads[1].complete(const WebDavResult.success(true));
      await until(() => !container.read(uploadQueueProvider).isProcessing);
      note('F04', {
        'originalSelection': 'a',
        'uploadDestinations': upload.destinations,
        'firstReadyNotificationSource': notifications.servers.first,
      });
    },
  );
  test(
    'F05 adding file while prior upload waits for Gotify drops the new item',
    () async {
      final n = container.read(uploadQueueProvider.notifier);
      notifications = container.read(gotifyProvider.notifier) as Notifications;
      notifications.gate = Completer<bool>();
      await n.addFiles([await file('one.txt')]);
      await until(() => upload.uploads.length == 1);
      upload.uploads[0].complete(const WebDavResult.success(true));
      await until(() => notifications.servers.isNotEmpty);
      await n.addFiles([await file('two.txt')]);
      expect(container.read(uploadQueueProvider).items.length, 2);
      notifications.gate!.complete(true);
      await until(() => !container.read(uploadQueueProvider).isProcessing);
      expect(container.read(uploadQueueProvider).items.length, 1);
      expect(upload.uploads.length, 1);
      note('F05', {
        'secondItemQueued': true,
        'secondItemLost': true,
        'actualUploadCalls': upload.uploads.length,
      });
    },
  );
  test('F06 cancelled upload completion corrupts replacement queue', () async {
    final n = container.read(uploadQueueProvider.notifier);
    await n.addFiles([await file('old.txt')]);
    await until(() => upload.uploads.length == 1);
    n.clearAll();
    await n.addFiles([await file('new.txt')]);
    await until(() => upload.uploads.length == 2);
    upload.uploads[0].complete(
      const WebDavResult.failure(
        WebDavConfigException(message: 'Upload cancelled'),
      ),
    );
    await until(() => !container.read(uploadQueueProvider).isProcessing);
    expect(
      container.read(uploadQueueProvider).items.single.fileName,
      'new.txt',
    );
    expect(
      container.read(uploadQueueProvider).items.single.status,
      UploadStatus.failed,
    );
    expect(upload.uploads[1].isCompleted, false);
    note('F06', {
      'newUploadStillInFlight': true,
      'newItemAlreadyMarkedFailed': true,
    });
    upload.uploads[1].complete(const WebDavResult.success(true));
    await Future<void>.delayed(Duration.zero);
  });
  test('F07 clearing downloads never resolves queued callers', () async {
    final s = DownloadService();
    final n = DownloadStateNotifier(s);
    n.setAutoCleanupEnabled(false);
    addTearDown(n.dispose);
    final first = n.downloadFile(remoteName: 'a', localPath: 'a');
    final second = n.downloadFile(remoteName: 'b', localPath: 'b');
    var secondCompleted = false;
    unawaited(
      second.then((_) {
        secondCompleted = true;
      }),
    );
    n.clearAll();
    s.files.first.complete(const WebDavResult.failure(fail));
    expect(await first, false);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(secondCompleted, false);
    expect(s.files.length, 1);
    note('F07', {
      'queuedCallerResolvedAfterCancel': secondCompleted,
      'remainingVisibleTasks': n.state.items.length,
    });
  });
  test(
    'F08 clearing a folder task does not cancel it or suppress completion',
    () async {
      final s = DownloadService();
      final n = DownloadStateNotifier(s);
      n.setAutoCleanupEnabled(false);
      addTearDown(n.dispose);
      final folder = n.downloadFolder(
        remoteFolderName: 'dir',
        localFolderPath: 'dir',
      );
      n.clearAll();
      expect(n.state.items, isEmpty);
      s.progress!('one.txt', 1, 2, 3, 3);
      s.folder.complete(const WebDavResult.success(2));
      final result = await folder;
      expect(result.isSuccess, true);
      expect(n.state.progress, 1);
      note('F08', {
        'clearedTaskStillReturnedSuccess': true,
        'stateRewrittenAfterClear': n.state.progress == 1,
      });
    },
  );
  test('F09 partial folder success leaves permanent pending tasks', () async {
    final s = DownloadService();
    final n = DownloadStateNotifier(s);
    n.setAutoCleanupEnabled(false);
    addTearDown(n.dispose);
    final folder = n.downloadFolder(
      remoteFolderName: 'dir',
      localFolderPath: 'dir',
    );
    s.progress!('one.txt', 1, 2, 3, 3);
    s.folder.complete(const WebDavResult.success(1));
    await folder;
    expect(n.state.isDownloading, false);
    expect(n.state.pendingCount, 1);
    expect(n.state.downloadedBytes, n.state.totalBytes);
    note('F09', {
      'reportedSuccess': true,
      'pendingCountAfterFinish': n.state.pendingCount,
      'reportedAllBytesDownloaded':
          n.state.downloadedBytes == n.state.totalBytes,
    });
  });
  test('F10 imported distinct URLs retain colliding server IDs', () {
    final imported = AppConfig(
      servers: [a.copyWith(serverUrl: 'https://different.invalid')],
    );
    final count = config.importFromString(imported.toJsonString());
    expect(count, 1);
    expect(
      config.state.requireValue.servers.where((s) => s.id == 'a').length,
      2,
    );
    note('F10', {'importedCount': count, 'sameIdDifferentServers': 2});
  });
  test('F11 import reports success although persistence fails', () async {
    store.saveResult = false;
    final count = config.importFromString(
      AppConfig(
        servers: [a.copyWith(id: 'c', serverUrl: 'https://import.invalid')],
      ).toJsonString(),
    );
    await Future<void>.delayed(Duration.zero);
    expect(count, 1);
    expect(config.state.requireValue.servers.any((s) => s.id == 'c'), true);
    note('F11', {
      'storeSaveReturnedFalse': true,
      'importReportedSuccess': true,
      'inMemoryOnly': true,
    });
  });
  test(
    'F09-real actual WebDAV partial folder is success, cached complete and stuck pending',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final requests = <String>[];
      final subscription = server.listen((request) async {
        requests.add('${request.method} ${request.uri.path}');
        await request.drain<void>();
        if (request.method == 'PROPFIND') {
          request.response.statusCode = 207;
          request.response.headers.contentType = ContentType(
            'application',
            'xml',
          );
          request.response.write(
            '''<?xml version="1.0" encoding="utf-8"?><d:multistatus xmlns:d="DAV:">
<d:response><d:href>/RemoteSend/Files/folder/</d:href><d:propstat><d:prop><d:displayname>folder</d:displayname><d:resourcetype><d:collection/></d:resourcetype></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>
<d:response><d:href>/RemoteSend/Files/folder/good.txt</d:href><d:propstat><d:prop><d:displayname>good.txt</d:displayname><d:resourcetype/><d:getcontentlength>3</d:getcontentlength></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>
<d:response><d:href>/RemoteSend/Files/folder/missing.txt</d:href><d:propstat><d:prop><d:displayname>missing.txt</d:displayname><d:resourcetype/><d:getcontentlength>3</d:getcontentlength></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>
</d:multistatus>''',
          );
        } else if (request.method == 'OPTIONS') {
          request.response.statusCode = 200;
        } else if (request.uri.path.endsWith('/good.txt')) {
          request.response.write('abc');
        } else {
          request.response.statusCode = 503;
          request.response.write('synthetic file failure');
        }
        await request.response.close();
      });
      final service = WebDavService()
        ..initializeWithServer(
          a.copyWith(serverUrl: 'http://127.0.0.1:${server.port}'),
        );
      final n = DownloadStateNotifier(service);
      n.setAutoCleanupEnabled(false);
      try {
        final local = '${temp.path}/partial-folder';
        final result = await n.downloadFolder(
          remoteFolderName: 'folder',
          localFolderPath: local,
        );
        expect(result.isSuccess, true);
        expect(result.data, 1);
        expect(await File('$local/good.txt').exists(), true);
        expect(await File('$local/missing.txt').exists(), false);
        expect(n.state.pendingCount, 1);
        final folder = RemoteFile(
          name: 'folder',
          path: '/RemoteSend/Files/folder',
          isDirectory: true,
          modifiedTime: DateTime(2026),
        );
        final cache = DownloadCacheNotifier();
        await cache.ready;
        await cache.markDownloaded(
          serverId: a.id,
          file: folder,
          localPath: local,
        );
        expect(cache.state.isDownloaded(serverId: a.id, file: folder), true);
        cache.dispose();
        note('F09-real', {
          'actualWebDavRequests': requests,
          'result': 'success(1/2)',
          'missingFileAbsent': true,
          'folderCacheTreatsAsDownloaded': true,
          'pendingItemsAfterFinish': n.state.pendingCount,
          'goodFileState': n.state.items.first.status.name,
        });
      } finally {
        n.dispose();
        service.disconnect();
        await subscription.cancel();
        await server.close(force: true);
      }
    }, RealHttp()),
  );
  test(
    'F13 an older failed configuration save rolls back a newer successful one',
    () async {
      final disk = RacingStore();
      final original = AppConfig(localName: 'original', themeMode: 'system');
      final n = Config(original, disk);
      final first = n.updateConfig(original.copyWith(themeMode: 'dark'));
      final second = n.updateConfig(
        n.state.requireValue.copyWith(localName: 'new successful name'),
      );
      disk.calls[1].complete(true);
      expect(await second, true);
      expect(n.state.requireValue.localName, 'new successful name');
      disk.calls[0].complete(false);
      expect(await first, false);
      expect(n.state.requireValue.localName, 'original');
      note('F13', {
        'newerSaveSucceeded': true,
        'runtimeRevertedToOlderState': true,
      });
      n.dispose();
    },
  );
  test(
    'F14 Android target reorder disables a previously enabled sync session',
    () async {
      final gotify = GotifyConfig(
        enabled: true,
        serverUrl: 'https://synthetic.invalid',
        appToken: 'synthetic-app',
        clientToken: 'synthetic-client',
        deviceId: 'device',
        targetDeviceIds: ['a', 'b'],
      );
      final app = AppConfig(localName: 'original', gotify: gotify);
      final vault = Vault(
        ClipboardSyncConfig(gotify: gotify, name: 'original', enabled: true),
      );
      final n = ClipboardSyncController(
        vault,
        android: true,
        canResumeAndroid: () async => true,
      );
      await n.configureConnection(app);
      expect(n.state.config!.enabled, true);
      await n.configureConnection(
        app.copyWith(gotify: gotify.copyWith(targetDeviceIds: ['b', 'a'])),
      );
      expect(n.state.config!.enabled, false);
      expect(vault.saved.enabled, false);
      expect(vault.stops, 1);
      note('F14', {'onlyTargetOrderChanged': true, 'syncPersistedOff': true});
      n.dispose();
    },
  );
  test(
    'F15 Android local-name edits never reach the running sync snapshot',
    () async {
      final gotify = GotifyConfig(
        enabled: true,
        serverUrl: 'https://synthetic.invalid',
        appToken: 'synthetic-app',
        clientToken: 'synthetic-client',
        deviceId: 'device',
      );
      final app = AppConfig(localName: 'original', gotify: gotify);
      final vault = Vault(
        ClipboardSyncConfig(gotify: gotify, name: 'original', enabled: true),
      );
      final n = ClipboardSyncController(
        vault,
        android: true,
        canResumeAndroid: () async => true,
      );
      await n.configureConnection(app);
      await n.configureConnection(app.copyWith(localName: 'new name'));
      expect(n.state.config!.name, 'original');
      expect(vault.saved.name, 'original');
      note('F15', {'appName': 'new name', 'syncSenderStill': 'original'});
      n.dispose();
    },
  );
  test('F12 upload omits empty nested directories', () async {
    final folder = Directory('${temp.path}/folder/empty/nested');
    await folder.create(recursive: true);
    await container
        .read(uploadQueueProvider.notifier)
        .addFolder('${temp.path}/folder');
    expect(upload.directories, ['/RemoteSend/Files/folder']);
    note('F12', {
      'createdRemoteDirectories': upload.directories,
      'emptyNestedFoldersLost': true,
    });
  });
}
