import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import '../models/download_queue.dart';
import '../services/webdav_service.dart';
import '../services/transfer_history_retention.dart';
import '../services/webdav_exceptions.dart';
import 'webdav_provider.dart';
import 'config_provider.dart';

class DownloadState {
  final bool isDownloading;
  final String? fileName;
  final double progress;
  final int currentFileIndex, totalFiles;
  final String? error;
  final DateTime? startTime;
  final double currentSpeed;
  final int totalBytes, downloadedBytes;
  final List<DownloadItem> items;
  const DownloadState({
    this.isDownloading = false,
    this.fileName,
    this.progress = 0,
    this.currentFileIndex = 0,
    this.totalFiles = 0,
    this.error,
    this.startTime,
    this.currentSpeed = 0,
    this.totalBytes = 0,
    this.downloadedBytes = 0,
    this.items = const [],
  });
  bool get isFolderDownload => totalFiles > 1;
  int get pendingCount =>
      items.where((i) => i.status == DownloadStatus.pending).length;
  int get completedCount =>
      items.where((i) => i.status == DownloadStatus.completed).length;
  int get failedCount =>
      items.where((i) => i.status == DownloadStatus.failed).length;
  DownloadItem? get currentItem =>
      items.where((i) => i.status == DownloadStatus.downloading).firstOrNull;
  String _size(num n) => n < 1024
      ? '$n B'
      : n < 1024 * 1024
      ? '${(n / 1024).toStringAsFixed(1)} KB'
      : n < 1024 * 1024 * 1024
      ? '${(n / 1024 / 1024).toStringAsFixed(1)} MB'
      : '${(n / 1024 / 1024 / 1024).toStringAsFixed(1)} GB';
  String get displaySpeed => '${_size(currentSpeed)}/s';
  String get displayTotalSize => _size(totalBytes);
  String get displayDownloadedSize => _size(downloadedBytes);
  Duration get elapsedTime =>
      startTime == null ? Duration.zero : DateTime.now().difference(startTime!);
  String _duration(Duration d) => d.inHours > 0
      ? '${d.inHours}:${d.inMinutes.remainder(60).toString().padLeft(2, '0')}:${d.inSeconds.remainder(60).toString().padLeft(2, '0')}'
      : '${d.inMinutes}:${d.inSeconds.remainder(60).toString().padLeft(2, '0')}';
  String get displayElapsedTime => _duration(elapsedTime);
  Duration get estimatedTotalDuration => currentSpeed <= 0
      ? Duration.zero
      : Duration(seconds: (totalBytes / currentSpeed).round());
  String get displayEstimatedDuration =>
      currentSpeed <= 0 ? '--:--' : _duration(estimatedTotalDuration);
  Duration get estimatedRemainingTime => currentSpeed <= 0
      ? Duration.zero
      : Duration(
          seconds:
              ((totalBytes - downloadedBytes).clamp(0, totalBytes) /
                      currentSpeed)
                  .round(),
        );
  String get displayRemainingTime =>
      currentSpeed <= 0 ? '--:--' : _duration(estimatedRemainingTime);
  String get statusText => isDownloading
      ? 'Downloading'
      : error != null || failedCount > 0
      ? 'Failed'
      : items.isNotEmpty && completedCount == items.length
      ? 'Completed'
      : 'Idle';
  DownloadState copyWith({
    bool? isDownloading,
    String? fileName,
    double? progress,
    int? currentFileIndex,
    int? totalFiles,
    String? error,
    DateTime? startTime,
    double? currentSpeed,
    int? totalBytes,
    int? downloadedBytes,
    List<DownloadItem>? items,
  }) => DownloadState(
    isDownloading: isDownloading ?? this.isDownloading,
    fileName: fileName ?? this.fileName,
    progress: progress ?? this.progress,
    currentFileIndex: currentFileIndex ?? this.currentFileIndex,
    totalFiles: totalFiles ?? this.totalFiles,
    error: error,
    startTime: startTime ?? this.startTime,
    currentSpeed: currentSpeed ?? this.currentSpeed,
    totalBytes: totalBytes ?? this.totalBytes,
    downloadedBytes: downloadedBytes ?? this.downloadedBytes,
    items: items ?? this.items,
  );
  DownloadState clear() => const DownloadState();
}

class _DownloadTask {
  _DownloadTask({
    required this.item,
    required this.service,
    this.folder = false,
    this.absolute = false,
    this.onCompleted,
  });
  final Future<void> Function()? onCompleted;
  final DownloadItem item;
  final WebDavService service;
  final bool folder, absolute;
  final completion = Completer<WebDavResult<int>>();
  _DownloadTask retry() => _DownloadTask(
    item: item.copyWith(status: DownloadStatus.pending, progress: 0),
    service: service,
    folder: folder,
    absolute: absolute,
    onCompleted: onCompleted,
  );
  void finish(WebDavResult<int> result) {
    if (!completion.isCompleted) completion.complete(result);
  }
}

/// Retains the parent completion action across retries of individual children.
class _FolderCompletion {
  _FolderCompletion(Iterable<String> paths, this.action)
    : pending = paths.toSet();
  final Set<String> pending;
  final Future<void> Function()? action;
  bool active = false, called = false;
  Future<void> succeeded(String path) async {
    pending.remove(path);
    if (active && pending.isEmpty && !called) {
      await action?.call();
      called = true;
    }
  }

  Future<void> activate() async {
    active = true;
    if (pending.isEmpty && !called) {
      await action?.call();
      called = true;
    }
  }
}

class DownloadStateNotifier extends StateNotifier<DownloadState> {
  DownloadStateNotifier(this._service) : super(const DownloadState()) {
    _historyRetention = TransferHistoryRetention(
      canPrune: () => !state.isDownloading,
      onExpired: _removeCompleted,
    );
    addListener(
      (next) => _historyRetention.update(
        next.items
            .where((i) => i.status == DownloadStatus.completed)
            .map((i) => i.id),
      ),
      fireImmediately: false,
    );
  }
  final WebDavService _service;
  final _queue = <_DownloadTask>[];
  final _tasks = <String, _DownloadTask>{};
  _DownloadTask? _active;
  CancelToken? _cancelToken;
  int _generation = 0, _nextItemId = 0;
  bool _processing = false;
  DateTime? _speedTime;
  int _speedBytes = 0;
  late final TransferHistoryRetention _historyRetention;
  static const _cancelled = WebDavResult<int>.failure(
    WebDavConfigException(
      message: 'Download cancelled',
      userMessage: 'Download cancelled',
    ),
  );
  void setAutoCleanupEnabled(bool enabled) =>
      _historyRetention.setEnabled(enabled);
  Future<bool> downloadFile({
    required String remoteName,
    required String localPath,
    int? fileSize,
    WebDavService? serviceOverride,
    Future<void> Function()? onCompleted,
  }) async {
    final item = DownloadItem(
      id: 'download_${_nextItemId++}',
      remotePath: remoteName,
      localPath: localPath,
      fileName: p.basename(localPath),
      fileSize: fileSize ?? 0,
    );
    return (await _enqueue(
      _DownloadTask(
        item: item,
        service: (serviceOverride ?? _service).snapshot(),
        onCompleted: onCompleted,
      ),
    )).isSuccess;
  }

  Future<WebDavResult<int>> downloadFolder({
    required String remoteFolderName,
    required String localFolderPath,
    WebDavService? serviceOverride,
    Future<void> Function()? onCompleted,
  }) {
    final item = DownloadItem(
      id: 'download_${_nextItemId++}',
      remotePath: remoteFolderName,
      localPath: localFolderPath,
      fileName: p.basename(localFolderPath),
      fileSize: 0,
    );
    return _enqueue(
      _DownloadTask(
        item: item,
        service: (serviceOverride ?? _service).snapshot(),
        folder: true,
        onCompleted: onCompleted,
      ),
    );
  }

  Future<WebDavResult<int>> _enqueue(
    _DownloadTask task, {
    bool replace = false,
  }) {
    _tasks[task.item.id] = task;
    _queue.add(task);
    state = state.copyWith(
      items: replace
          ? state.items
                .map((i) => i.id == task.item.id ? task.item : i)
                .toList()
          : [...state.items, task.item],
    );
    _recount();
    _ensureProcessing();
    return task.completion.future;
  }

  bool _current(int generation, _DownloadTask task) =>
      mounted && generation == _generation && identical(_active, task);
  void _update(String id, DownloadItem Function(DownloadItem) change) {
    state = state.copyWith(
      items: state.items.map((i) => i.id == id ? change(i) : i).toList(),
      error: state.error,
    );
    _recount();
  }

  void _recount() {
    if (state.items.isEmpty && !state.isDownloading) {
      state = state.clear();
      return;
    }
    final total = state.items.fold<int>(0, (n, i) => n + i.fileSize);
    final bytes = state.items.fold<int>(
      0,
      (n, i) => n + (i.fileSize * i.progress.clamp(0, 1)).round(),
    );
    state = state.copyWith(
      totalFiles: state.items.length,
      totalBytes: total,
      downloadedBytes: bytes,
      progress: total > 0
          ? bytes / total
          : state.items.isNotEmpty && state.completedCount == state.items.length
          ? 1
          : 0,
      error: state.error,
    );
  }

  void _progress(String id, int downloaded, int total) {
    _update(
      id,
      (i) => i.copyWith(
        progress: total > 0 ? (downloaded / total).clamp(0, 1) : 0,
      ),
    );
    final now = DateTime.now(),
        ms = DateTime.now()
            .difference(_speedTime ?? DateTime.now())
            .inMilliseconds;
    if (ms >= 300) {
      state = state.copyWith(
        currentSpeed:
            (state.downloadedBytes - _speedBytes).clamp(0, state.totalBytes) *
            1000 /
            ms,
        error: state.error,
      );
      _speedTime = now;
      _speedBytes = state.downloadedBytes;
    }
  }

  void _ensureProcessing() {
    if (_processing) return;
    _processing = true;
    _speedTime = DateTime.now();
    _speedBytes = state.downloadedBytes;
    unawaited(_run(_generation));
  }

  Future<void> _run(int generation) async {
    while (mounted && generation == _generation && _queue.isNotEmpty) {
      final task = _queue.removeAt(0);
      _active = task;
      final token = CancelToken();
      _cancelToken = token;
      _update(
        task.item.id,
        (i) => i.copyWith(status: DownloadStatus.downloading),
      );
      state = state.copyWith(
        isDownloading: true,
        fileName: task.item.fileName,
        currentFileIndex: state.completedCount + 1,
        startTime: state.startTime ?? DateTime.now(),
        error: state.error,
      );
      WebDavResult<int> result;
      try {
        if (task.folder) {
          result = await _folder(task, generation, token);
        } else {
          final file = task.absolute
              ? await task.service.downloadFileFromPath(
                  task.item.remotePath,
                  task.item.localPath,
                  cancelToken: token,
                  onProgress: (done, total) {
                    if (_current(generation, task)) {
                      _progress(task.item.id, done, total);
                    }
                  },
                )
              : await task.service.downloadFile(
                  task.item.remotePath,
                  task.item.localPath,
                  cancelToken: token,
                  onProgress: (done, total) {
                    if (_current(generation, task)) {
                      _progress(task.item.id, done, total);
                    }
                  },
                );
          result = file.isSuccess
              ? const WebDavResult.success(1)
              : WebDavResult.failure(file.error);
          if (file.isSuccess && _current(generation, task)) {
            await task.onCompleted?.call();
          }
          if (_current(generation, task)) {
            _update(
              task.item.id,
              (i) => i.copyWith(
                status: file.isSuccess
                    ? DownloadStatus.completed
                    : DownloadStatus.failed,
                progress: file.isSuccess ? 1 : i.progress,
                error: file.error?.userMessage,
              ),
            );
          }
        }
      } catch (error) {
        result = WebDavResult.failure(
          WebDavUnknownException(
            message: 'Download failed',
            originalError: error,
          ),
        );
      }
      if (!_current(generation, task)) {
        task.finish(_cancelled);
        return;
      }
      if (result.isFailure) {
        _update(
          task.item.id,
          (i) => i.copyWith(
            status: DownloadStatus.failed,
            error: result.error?.userMessage,
          ),
        );
        state = state.copyWith(error: result.error?.userMessage);
      }
      task.finish(result);
      _active = null;
      _cancelToken = null;
    }
    if (!mounted || generation != _generation) return;
    _processing = false;
    state = state.copyWith(
      isDownloading: false,
      currentSpeed: 0,
      error: state.error,
    );
    _recount();
  }

  Future<WebDavResult<int>> _folder(
    _DownloadTask task,
    int generation,
    CancelToken token,
  ) async {
    final children = <String, String>{};
    _FolderCompletion? completion;
    WebDavResult<int> result;
    try {
      result = await task.service.downloadFolder(
        task.item.remotePath,
        task.item.localPath,
        cancelToken: token,
        onFilesCollected: (files) {
          if (!_current(generation, task)) return;
          if (files.isEmpty) return;
          completion = _FolderCompletion(
            files.map((file) => file.remotePath),
            task.onCompleted,
          );
          final items = <DownloadItem>[];
          for (final file in files) {
            final item = DownloadItem(
              id: 'download_${_nextItemId++}',
              remotePath: file.remotePath,
              localPath: p.join(task.item.localPath, file.relativePath),
              fileName: file.fileName,
              fileSize: file.fileSize,
            );
            items.add(item);
            children[file.remotePath] = item.id;
            _tasks[item.id] = _DownloadTask(
              item: item,
              service: task.service,
              absolute: true,
              onCompleted: () => completion!.succeeded(file.remotePath),
            );
          }
          _tasks.remove(task.item.id);
          state = state.copyWith(
            items: state.items
                .expand((i) => i.id == task.item.id ? items : [i])
                .toList(),
            error: state.error,
          );
          _recount();
        },
        onProgress: (name, current, total, done, size) {
          if (!_current(generation, task) ||
              current < 1 ||
              current > children.length) {
            return;
          }
          final id = children.values.elementAt(current - 1);
          _update(id, (i) => i.copyWith(status: DownloadStatus.downloading));
          state = state.copyWith(
            fileName: name,
            currentFileIndex: state.items.indexWhere((i) => i.id == id) + 1,
            error: state.error,
          );
          _progress(id, done, size);
        },
        onFileResult: (file, value) {
          if (!_current(generation, task)) return;
          final id = children[file.remotePath];
          if (id == null) return;
          _update(
            id,
            (i) => i.copyWith(
              status: value.isSuccess
                  ? DownloadStatus.completed
                  : DownloadStatus.failed,
              progress: value.isSuccess ? 1 : i.progress,
              error: value.error?.userMessage,
            ),
          );
        },
      );
    } catch (error) {
      result = WebDavResult.failure(
        WebDavUnknownException(
          message: 'Folder download failed',
          originalError: error,
        ),
      );
    }
    if (!_current(generation, task)) return _cancelled;
    // Also fail closed for old/custom services that only return a partial count.
    if (result.isSuccess &&
        children.isNotEmpty &&
        (result.data != children.length ||
            state.items.any(
              (i) =>
                  children.containsValue(i.id) &&
                  i.status == DownloadStatus.failed,
            ))) {
      result = WebDavResult.failure(
        WebDavFolderException(
          completed: result.data ?? 0,
          failedPaths: ['incomplete folder'],
        ),
      );
    }
    final ids = children.isEmpty ? {task.item.id} : children.values.toSet();
    state = state.copyWith(
      items: state.items.map((i) {
        if (!ids.contains(i.id) ||
            i.status == DownloadStatus.completed ||
            i.status == DownloadStatus.failed) {
          return i;
        }
        return i.copyWith(
          status: result.isSuccess
              ? DownloadStatus.completed
              : DownloadStatus.failed,
          progress: result.isSuccess ? 1 : i.progress,
          error: result.error?.userMessage,
        );
      }).toList(),
      error: result.error?.userMessage,
    );
    _recount();
    if (completion != null) {
      for (final entry in children.entries) {
        if (state.items.any(
          (i) => i.id == entry.value && i.status == DownloadStatus.completed,
        )) {
          await completion!.succeeded(entry.key);
        }
      }
      await completion!.activate();
    } else if (result.isSuccess) {
      await task.onCompleted?.call();
    }
    return result;
  }

  void retryFailed([String? id]) {
    final failed = state.items
        .where(
          (i) =>
              i.status == DownloadStatus.failed && (id == null || id == i.id),
        )
        .toList();
    for (final item in failed) {
      final task = _tasks[item.id];
      if (task != null) unawaited(_enqueue(task.retry(), replace: true));
    }
  }

  void clearCompleted() => _removeCompleted(
    state.items
        .where((i) => i.status == DownloadStatus.completed)
        .map((i) => i.id)
        .toSet(),
  );
  void _removeCompleted(Set<String> ids) {
    if (!mounted || state.isDownloading) return;
    for (final id in ids) {
      _tasks.remove(id);
    }
    state = state.copyWith(
      items: state.items
          .where(
            (i) => i.status != DownloadStatus.completed || !ids.contains(i.id),
          )
          .toList(),
      error: state.error,
    );
    _recount();
  }

  void clearFailed() {
    if (state.isDownloading) return;
    for (final item in state.items.where(
      (i) => i.status == DownloadStatus.failed,
    )) {
      _tasks.remove(item.id);
    }
    state = state.copyWith(
      items: state.items
          .where((i) => i.status != DownloadStatus.failed)
          .toList(),
    );
    _recount();
  }

  void _cancel() {
    ++_generation;
    _cancelToken?.cancel();
    _cancelToken = null;
    _active?.finish(_cancelled);
    _active = null;
    for (final task in _queue) {
      task.finish(_cancelled);
    }
    _queue.clear();
    _tasks.clear();
    _processing = false;
  }

  void clearAll() {
    _cancel();
    state = state.clear();
  }

  @override
  void dispose() {
    _cancel();
    _historyRetention.dispose();
    super.dispose();
  }
}

final downloadStateProvider =
    StateNotifierProvider<DownloadStateNotifier, DownloadState>((ref) {
      final notifier = DownloadStateNotifier(
        ref.watch(webDavFilesServiceProvider),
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
