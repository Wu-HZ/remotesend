import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import '../models/server_config.dart';
import '../models/upload_queue.dart';
import '../services/webdav_service.dart';
import '../services/transfer_history_retention.dart';
import '../services/webdav_exceptions.dart';
import 'config_provider.dart';
import 'gotify_provider.dart';
import 'webdav_provider.dart';

class _UploadSource {
  _UploadSource(this.service, this.server);
  final WebDavService service;
  final ServerConfig? server;
}

class UploadQueueNotifier extends StateNotifier<UploadQueueState> {
  UploadQueueNotifier(
    this._service,
    this._ref, {
    Duration historyRetention = const Duration(minutes: 5),
  }) : super(const UploadQueueState()) {
    _historyRetention = TransferHistoryRetention(
      retention: historyRetention,
      canPrune: () => !state.isProcessing,
      onExpired: _removeCompleted,
    );
    addListener(
      (next) => _historyRetention.update(
        next.items
            .where((i) => i.status == UploadStatus.completed)
            .map((i) => i.id),
      ),
      fireImmediately: false,
    );
  }
  final WebDavService _service;
  final Ref _ref;
  final _sources = <String, _UploadSource>{};
  int _generation = 0, _nextItemId = 0;
  bool _running = false;
  DateTime? _speedTime;
  int _speedBytes = 0;
  CancelToken? _cancelToken;
  late final TransferHistoryRetention _historyRetention;
  void setAutoCleanupEnabled(bool enabled) =>
      _historyRetention.setEnabled(enabled);
  _UploadSource _source() =>
      _UploadSource(_service.snapshot(), _ref.read(activeFilesServerProvider));

  Future<void> addFiles(
    List<String> localPaths, {
    String? remoteBasePath,
  }) async {
    await _enqueueFiles(localPaths, remoteBasePath: remoteBasePath);
  }

  Future<String?> addAutomatedFile(
    String path, {
    required String remoteName,
  }) async => (await _enqueueFiles(
    [path],
    remoteName: remoteName,
    automated: true,
  )).firstOrNull;
  Future<List<String>> _enqueueFiles(
    List<String> paths, {
    String? remoteBasePath,
    String? remoteName,
    bool automated = false,
  }) async {
    final source = _source(), generation = _generation;
    final items = <UploadItem>[];
    for (final path in paths) {
      final file = File(path);
      if (!await file.exists()) continue;
      final stat = await file.stat();
      final name = remoteName ?? p.basename(path);
      items.add(
        UploadItem(
          id: 'upload_${_nextItemId++}',
          localPath: path,
          remotePath: '${remoteBasePath ?? '/RemoteSend/Files'}/$name',
          fileName: name,
          fileSize: stat.size,
          automated: automated,
          serverId: source.server?.id,
        ),
      );
    }
    if (!mounted || generation != _generation) return [];
    _append(items, source);
    return items.map((i) => i.id).toList();
  }

  Future<void> addFolder(
    String localFolderPath, {
    String remoteParentPath = '/RemoteSend/Files',
  }) async {
    final source = _source(), generation = _generation;
    final folder = Directory(localFolderPath);
    if (!await folder.exists()) return;
    final base = '$remoteParentPath/${p.basename(localFolderPath)}';
    final items = <UploadItem>[];
    void directory(String local, String remote) => items.add(
      UploadItem(
        id: 'upload_${_nextItemId++}',
        localPath: local,
        remotePath: remote,
        fileName: p.basename(local),
        fileSize: 0,
        serverId: source.server?.id,
        isDirectory: true,
      ),
    );
    directory(localFolderPath, base);
    await for (final entity in folder.list(
      recursive: true,
      followLinks: false,
    )) {
      final relative = p
          .relative(entity.path, from: localFolderPath)
          .replaceAll('\\', '/');
      if (entity is Directory) {
        directory(entity.path, '$base/$relative');
      } else if (entity is File) {
        items.add(
          UploadItem(
            id: 'upload_${_nextItemId++}',
            localPath: entity.path,
            remotePath: '$base/$relative',
            fileName: p.basename(entity.path),
            fileSize: (await entity.stat()).size,
            serverId: source.server?.id,
          ),
        );
      }
    }
    // Parents are created before any child, including entirely empty trees.
    items.sort(
      (a, b) => a.isDirectory != b.isDirectory
          ? (a.isDirectory ? -1 : 1)
          : a.remotePath.length.compareTo(b.remotePath.length),
    );
    if (mounted && generation == _generation) _append(items, source);
  }

  void _append(List<UploadItem> items, _UploadSource source) {
    if (items.isEmpty) return;
    for (final i in items) {
      _sources[i.id] = source;
    }
    state = state.copyWith(items: [...state.items, ...items]);
    _recount();
    _start();
  }

  void _update(String id, UploadItem Function(UploadItem) change) {
    state = state.copyWith(
      items: state.items.map((i) => i.id == id ? change(i) : i).toList(),
    );
    _recount();
  }

  void _recount() {
    final total = state.items.fold<int>(0, (n, i) => n + i.fileSize);
    final done = state.items.fold<int>(
      0,
      (n, i) => n + (i.fileSize * i.progress.clamp(0, 1)).round(),
    );
    state = state.copyWith(totalBytes: total, uploadedBytes: done);
  }

  bool _current(int generation) => mounted && generation == _generation;
  void _start() {
    if (_running || !state.items.any((i) => i.status == UploadStatus.pending)) {
      return;
    }
    _running = true;
    _speedTime = DateTime.now();
    _speedBytes = state.uploadedBytes;
    state = state.copyWith(isProcessing: true, startTime: DateTime.now());
    unawaited(_run(_generation));
  }

  Future<void> _run(int generation) async {
    while (_current(generation)) {
      final item = state.items
          .where((i) => i.status == UploadStatus.pending)
          .firstOrNull;
      if (item == null) break;
      final source = _sources[item.id];
      final token = CancelToken();
      _cancelToken = token;
      _update(item.id, (i) => i.copyWith(status: UploadStatus.uploading));
      WebDavResult<bool> result;
      try {
        result = source == null
            ? const WebDavResult.failure(
                WebDavConfigException(message: 'Missing upload source'),
              )
            : item.isDirectory
            ? await source.service.createRemoteDirectory(item.remotePath)
            : await source.service.uploadFileToPath(
                item.localPath,
                item.remotePath,
                cancelToken: token,
                onProgress: (progress) {
                  if (!_current(generation)) return;
                  _update(
                    item.id,
                    (i) => i.copyWith(progress: progress.clamp(0, 1)),
                  );
                  final now = DateTime.now();
                  final ms = now.difference(_speedTime ?? now).inMilliseconds;
                  if (ms >= 300) {
                    state = state.copyWith(
                      currentSpeed:
                          (state.uploadedBytes - _speedBytes).clamp(
                            0,
                            state.totalBytes,
                          ) *
                          1000 /
                          ms,
                    );
                    _speedTime = now;
                    _speedBytes = state.uploadedBytes;
                  }
                },
              );
      } catch (error) {
        result = WebDavResult.failure(
          WebDavUnknownException(
            message: 'Upload failed',
            originalError: error,
          ),
        );
      }
      if (!_current(generation)) return;
      _cancelToken = null;
      _update(
        item.id,
        (i) => i.copyWith(
          status: result.isSuccess
              ? UploadStatus.completed
              : UploadStatus.failed,
          progress: result.isSuccess ? 1 : i.progress,
          error: result.error?.userMessage,
        ),
      );
      if (result.isSuccess && !item.isDirectory && source?.server != null) {
        unawaited(_notify(source!.server!, item));
      }
      // Failures stay bound to their original source, never silently retarget via pending page.
    }
    if (!_current(generation)) return;
    _running = false;
    state = state.copyWith(isProcessing: false, currentSpeed: 0);
    unawaited(_refresh());
  }

  Future<void> _notify(ServerConfig server, UploadItem item) async {
    try {
      await _ref
          .read(gotifyProvider.notifier)
          .publishFileReady(
            server: server,
            remotePath: item.remotePath,
            fileName: item.fileName,
            fileSize: item.fileSize,
          );
    } catch (_) {
      /* Gotify manages notification failures independently. */
    }
  }

  Future<void> _refresh() async {
    try {
      if (mounted) await _ref.read(fileListProvider.notifier).refresh();
    } catch (_) {
      /* A listing error does not undo an upload. */
    }
  }

  void clearCompleted() => _removeCompleted(
    state.items
        .where((i) => i.status == UploadStatus.completed)
        .map((i) => i.id)
        .toSet(),
  );
  void _removeCompleted(Set<String> ids) {
    if (!mounted || state.isProcessing) return;
    for (final id in ids) {
      _sources.remove(id);
    }
    final remaining = state.items
        .where((i) => i.status != UploadStatus.completed || !ids.contains(i.id))
        .toList();
    state = remaining.isEmpty
        ? state.clear()
        : state.copyWith(items: remaining);
    _recount();
  }

  void clearAll() {
    ++_generation;
    _cancelToken?.cancel();
    _cancelToken = null;
    _running = false;
    _sources.clear();
    state = state.clear();
  }

  void retryFailed([String? id]) {
    state = state.copyWith(
      items: state.items
          .map(
            (i) => i.status == UploadStatus.failed && (id == null || i.id == id)
                ? i.copyWith(status: UploadStatus.pending, progress: 0)
                : i,
          )
          .toList(),
    );
    _recount();
    _start();
  }

  @override
  void dispose() {
    ++_generation;
    _cancelToken?.cancel();
    _historyRetention.dispose();
    super.dispose();
  }
}

final uploadQueueProvider =
    StateNotifierProvider<UploadQueueNotifier, UploadQueueState>((ref) {
      final notifier = UploadQueueNotifier(
        ref.watch(webDavFilesServiceProvider),
        ref,
      );
      notifier.setAutoCleanupEnabled(
        ref.read(autoClearTransferHistoryProvider),
      );
      ref.listen<bool>(
        autoClearTransferHistoryProvider,
        (_, enabled) => notifier.setAutoCleanupEnabled(enabled),
      );
      return notifier;
    });
