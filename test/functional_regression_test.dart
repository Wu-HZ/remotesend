// Correct-behavior regressions for F01-F15 from the build22 functional audit.
// All data is synthetic; only the loopback WebDAV fixture uses a real socket.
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
  @override
  WebDavService snapshot() => PinnedUpload(this, bound);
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

class PinnedUpload extends WebDavService {
  PinnedUpload(this.owner, this.target);
  final UploadService owner;
  final String target;
  @override
  Future<WebDavResult<bool>> uploadFileToPath(
    String path,
    String remote, {
    void Function(double)? onProgress,
    CancelToken? cancelToken,
  }) {
    final prior = owner.bound;
    owner.bound = target;
    final result = owner.uploadFileToPath(
      path,
      remote,
      onProgress: onProgress,
      cancelToken: cancelToken,
    );
    owner.bound = prior;
    return result;
  }

  @override
  Future<WebDavResult<bool>> createRemoteDirectory(String path) =>
      owner.createRemoteDirectory(path);
}

class MessageService extends WebDavService {
  int version = 0;
  @override
  Future<WebDavResult<MessageSnapshot>> readMessageSnapshot(String date) async {
    final stamp = version;
    final result = await readMessagesFile(date);
    return result.isFailure
        ? WebDavResult.failure(result.error)
        : WebDavResult.success(MessageSnapshot(result.data!, eTag: '"$stamp"'));
  }

  @override
  Future<WebDavResult<bool>> writeMessageSnapshot(
    String date,
    String content,
    MessageSnapshot snapshot,
  ) async {
    if (snapshot.eTag != '"$version"') return const WebDavResult.success(false);
    version++;
    disk = content;
    return const WebDavResult.success(true);
  }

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

  @override
  Future<ClipboardSyncConfig?> renameAndroid(String name) async {
    saved = saved.copyWith(name: name);
    return saved;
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
    CancelToken? cancelToken,
    void Function(RemoteFileInfo, WebDavResult<bool>)? onFileResult,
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
  for (var i = 0; i < 1000 && !predicate(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
  expect(predicate(), true);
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

  test('F01 read failure refuses send and preserves history', () async {
    messages.readFails = true;
    final n = container.read(messageHistoryProvider.notifier);
    final success = await n.sendMessage('new');
    final content = jsonDecode(messages.disk) as List;
    expect(success, false);
    expect(content.length, 1);
    expect(content.single['content'], 'old');
  });
  test('F01b deletion read failure preserves unrelated history', () async {
    messages.readFails = true;
    final success = await container
        .read(messageHistoryProvider.notifier)
        .deleteMessages({'unrelated'});
    expect(success, false);
    expect((jsonDecode(messages.disk) as List).single['id'], 'old');
  });
  test('F01 malformed existing history is never overwritten', () async {
    messages.disk = '[{"id":"old","timestamp":"invalid"}]';
    final before = messages.disk;
    final n = container.read(messageHistoryProvider.notifier);
    expect(await n.sendMessage('new'), false);
    expect(await n.deleteMessages({'old'}), false);
    expect(messages.disk, before);
    expect(messages.version, 0);
  });
  test('F02 concurrent sends preserve both messages', () async {
    final n = container.read(messageHistoryProvider.notifier);
    final result = await Future.wait([
      n.sendMessage('first'),
      n.sendMessage('second'),
    ]);
    final texts = (jsonDecode(messages.disk) as List)
        .map((e) => e['content'])
        .toList();
    expect(result, [true, true]);
    expect(texts, unorderedEquals(['old', 'first', 'second']));
  });
  test('F03 late date A response cannot replace selected date B', () async {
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
      'date B',
    );
  });
  test(
    'F03 late history from a previous server cannot populate the new source',
    () async {
      final date = container.read(selectedDateProvider);
      messages.pending[date] = Completer();
      final n = container.read(messageHistoryProvider.notifier);
      final read = n.loadMessagesForDate(date);
      await config.switchTextServer('b');
      messages.pending[date]!.complete(
        WebDavResult.success(jsonEncode([message('old server')])),
      );
      await read;
      expect(container.read(messageHistoryProvider).messages, isEmpty);
      expect(container.read(messageHistoryProvider).isLoading, false);
    },
  );
  test(
    'F04 upload queue and notifications stay pinned to original server',
    () async {
      final n = container.read(uploadQueueProvider.notifier);
      await n.addFiles([await file('one.txt'), await file('two.txt')]);
      await until(() => upload.uploads.length == 1);
      await config.switchFilesServer('b');
      upload.uploads[0].complete(const WebDavResult.success(true));
      await until(() => upload.uploads.length == 2);
      expect(upload.destinations, ['a', 'a']);
      expect(notifications.servers.first, 'a');
      upload.uploads[1].complete(const WebDavResult.success(true));
      await until(() => !container.read(uploadQueueProvider).isProcessing);
    },
  );
  test(
    'F05 adding during Gotify notification preserves and processes new item',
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
      await until(() => upload.uploads.length == 2);
      upload.uploads[1].complete(const WebDavResult.success(true));
      await until(() => !container.read(uploadQueueProvider).isProcessing);
      expect(container.read(uploadQueueProvider).items.length, 2);
      expect(upload.uploads.length, 2);
    },
  );
  test(
    'F06 cancelled upload callbacks cannot corrupt replacement queue',
    () async {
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
      await Future<void>.delayed(Duration.zero);
      expect(container.read(uploadQueueProvider).isProcessing, true);
      expect(
        container.read(uploadQueueProvider).items.single.fileName,
        'new.txt',
      );
      expect(
        container.read(uploadQueueProvider).items.single.status,
        UploadStatus.uploading,
      );
      expect(upload.uploads[1].isCompleted, false);
      upload.uploads[1].complete(const WebDavResult.success(true));
      await Future<void>.delayed(Duration.zero);
    },
  );
  test('F07 a cleared worker cannot stop a replacement download run', () async {
    final service = DownloadService();
    final n = DownloadStateNotifier(service);
    addTearDown(n.dispose);
    n.setAutoCleanupEnabled(false);
    final old = n.downloadFile(remoteName: 'old', localPath: 'old');
    n.clearAll();
    expect(await old, false);
    final next = n.downloadFile(remoteName: 'next', localPath: 'next');
    service.files[0].complete(const WebDavResult.failure(fail));
    await Future<void>.delayed(Duration.zero);
    expect(n.state.isDownloading, true);
    expect(n.state.items.single.fileName, 'next');
    service.files[1].complete(const WebDavResult.success(true));
    expect(await next, true);
    expect(n.state.completedCount, 1);
  });
  test('F08 a queued file and folder use a single worker', () async {
    final service = DownloadService();
    final n = DownloadStateNotifier(service);
    addTearDown(n.dispose);
    n.setAutoCleanupEnabled(false);
    final first = n.downloadFile(remoteName: 'one', localPath: 'one');
    final folder = n.downloadFolder(
      remoteFolderName: 'dir',
      localFolderPath: 'dir',
    );
    expect(service.progress, isNull);
    service.files[0].complete(const WebDavResult.success(true));
    expect(await first, true);
    await until(() => service.progress != null);
    expect(n.state.items.first.status.name, 'completed');
    service.folder.complete(const WebDavResult.success(2));
    expect((await folder).isSuccess, true);
    expect(n.state.pendingCount, 0);
    expect(n.state.completedCount, 3);
  });
  test('F07 clearing downloads resolves every caller', () async {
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
    expect(secondCompleted, true);
    expect(s.files.length, 1);
  });
  test(
    'F08 folder clear cancels caller and suppresses late callbacks',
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
      expect(result.isSuccess, false);
      expect(n.state.progress, 0);
    },
  );
  test(
    'F09 partial folder results are failure with no pending items',
    () async {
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
      expect(n.state.pendingCount, 0);
      expect(n.state.failedCount, greaterThan(0));
      expect(n.state.downloadedBytes, lessThan(n.state.totalBytes));
    },
  );
  test('F10 imported different URLs receive unique server IDs', () async {
    final imported = AppConfig(
      servers: [a.copyWith(serverUrl: 'https://different.invalid')],
    );
    final count = await config.importFromString(imported.toJsonString());
    expect(count, 1);
    expect(
      config.state.requireValue.servers.where((s) => s.id == 'a').length,
      1,
    );
    expect(
      config.state.requireValue.servers.map((s) => s.id).toSet().length,
      3,
    );
  });
  test(
    'F11 failed persistence reports failure and restores configuration',
    () async {
      store.saveResult = false;
      final count = await config.importFromString(
        AppConfig(
          servers: [a.copyWith(id: 'c', serverUrl: 'https://import.invalid')],
        ).toJsonString(),
      );
      await Future<void>.delayed(Duration.zero);
      expect(count, -2);
      expect(config.state.requireValue.servers.any((s) => s.id == 'c'), false);
    },
  );
  test(
    'F09-real failed GET makes folder incomplete without cache or pending',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final requests = <String>[];
      var repaired = false;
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
        } else if (request.uri.path.endsWith('/good.txt') || repaired) {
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
      final cache = DownloadCacheNotifier();
      await cache.ready;
      final folder = RemoteFile(
        name: 'folder',
        path: '/RemoteSend/Files/folder',
        isDirectory: true,
        modifiedTime: DateTime(2026),
      );
      var completed = 0;
      try {
        final local = '${temp.path}/partial-folder';
        final result = await n.downloadFolder(
          remoteFolderName: 'folder',
          localFolderPath: local,
          onCompleted: () async {
            completed++;
            await cache.markDownloaded(
              serverId: a.id,
              file: folder,
              localPath: local,
            );
          },
        );
        expect(result.isSuccess, false);
        expect(await File('$local/good.txt').exists(), true);
        expect(await File('$local/missing.txt').exists(), false);
        expect(n.state.pendingCount, 0);
        expect(n.state.items.first.status.name, 'completed');
        expect(n.state.items.last.status.name, 'failed');
        expect(cache.state.isDownloaded(serverId: a.id, file: folder), false);
        expect(completed, 0);
        repaired = true;
        n.retryFailed(n.state.items.last.id);
        await until(() => !n.state.isDownloading);
        expect(n.state.failedCount, 0);
        expect(n.state.completedCount, 2);
        expect(completed, 1);
        expect(cache.state.isDownloaded(serverId: a.id, file: folder), true);
        expect(await File('$local/missing.txt').readAsString(), 'abc');
        expect(
          requests
              .where((r) => r == 'GET /RemoteSend/Files/folder/good.txt')
              .length,
          1,
        );
      } finally {
        cache.dispose();
        n.dispose();
        service.disconnect();
        await subscription.cancel();
        await server.close(force: true);
      }
    }, RealHttp()),
  );
  test(
    'F13 failed older save cannot roll back a newer successful configuration',
    () async {
      final disk = RacingStore();
      final original = AppConfig(localName: 'original', themeMode: 'system');
      final n = Config(original, disk);
      final first = n.updateConfig(original.copyWith(themeMode: 'dark'));
      final second = n.updateConfig(
        n.state.requireValue.copyWith(localName: 'new successful name'),
      );
      await until(() => disk.calls.length == 1);
      disk.calls[0].complete(false);
      expect(await first, false);
      await until(() => disk.calls.length == 2);
      disk.calls[1].complete(true);
      expect(await second, true);
      expect(n.state.requireValue.localName, 'new successful name');
      n.dispose();
    },
  );
  test('F14 Android target order changes preserve enabled sync', () async {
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
    expect(n.state.config!.enabled, true);
    expect(vault.saved.enabled, true);
    expect(vault.stops, 0);
    n.dispose();
  });
  test('F15 Android name edits update the sync snapshot', () async {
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
    expect(n.state.config!.name, 'new name');
    expect(vault.saved.name, 'new name');
    n.dispose();
  });
  test(
    'F10b import deduplicates normalized endpoints within a batch and separates accounts',
    () async {
      final source = AppConfig(
        servers: [
          a.copyWith(serverUrl: 'https://new.invalid'),
          a.copyWith(serverUrl: 'https://new.invalid/'),
          a.copyWith(username: 'other-account'),
        ],
      );
      expect(await config.importFromString(source.toJsonString()), 2);
      final servers = config.state.requireValue.servers;
      expect(servers.length, 4);
      expect(servers.map((s) => s.id).toSet().length, 4);
    },
  );
  test(
    'F16 upload retry retains source after server selection changes',
    () async {
      final n = container.read(uploadQueueProvider.notifier);
      await n.addFiles([await file('retry.txt')]);
      await until(() => upload.uploads.length == 1);
      upload.uploads[0].complete(const WebDavResult.failure(fail));
      await until(() => !container.read(uploadQueueProvider).isProcessing);
      final id = container.read(uploadQueueProvider).items.single.id;
      await config.switchFilesServer('b');
      n.retryFailed(id);
      await until(() => upload.uploads.length == 2);
      expect(upload.destinations, ['a', 'a']);
      upload.uploads[1].complete(const WebDavResult.success(true));
      await until(() => !container.read(uploadQueueProvider).isProcessing);
      expect(
        container.read(uploadQueueProvider).items.single.status,
        UploadStatus.completed,
      );
    },
  );
  test(
    'F16 download retry keeps explicit source rather than the active default',
    () async {
      final active = DownloadService(), original = DownloadService();
      final n = DownloadStateNotifier(active);
      addTearDown(n.dispose);
      n.setAutoCleanupEnabled(false);
      var completions = 0;
      final initial = n.downloadFile(
        remoteName: 'retry.txt',
        localPath: 'retry.txt',
        fileSize: 3,
        serviceOverride: original,
        onCompleted: () async {
          completions++;
        },
      );
      original.files[0].complete(const WebDavResult.failure(fail));
      expect(await initial, false);
      expect(completions, 0);
      n.retryFailed(n.state.items.single.id);
      await until(() => original.files.length == 2);
      expect(active.files, isEmpty);
      original.files[1].complete(const WebDavResult.success(true));
      await until(() => !n.state.isDownloading);
      expect(n.state.items.single.status.name, 'completed');
      expect(completions, 1);
    },
  );
  test('F12 upload preserves empty nested directories', () async {
    final folder = Directory('${temp.path}/folder/empty/nested');
    await folder.create(recursive: true);
    await container
        .read(uploadQueueProvider.notifier)
        .addFolder('${temp.path}/folder');
    await until(() => !container.read(uploadQueueProvider).isProcessing);
    expect(upload.directories, [
      '/RemoteSend/Files/folder',
      '/RemoteSend/Files/folder/empty',
      '/RemoteSend/Files/folder/empty/nested',
    ]);
    expect(container.read(uploadQueueProvider).overallProgress,1);
  });
}
