import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart' show HardwareKeyboard;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:mime/mime.dart';
import 'package:share_plus/share_plus.dart';
import 'package:super_clipboard/super_clipboard.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';
import '../l10n/app_localizations.dart';
import '../models/server_config.dart';
import '../providers/config_provider.dart';
import '../providers/webdav_provider.dart';
import '../providers/upload_queue_provider.dart';
import '../providers/download_cache_provider.dart';
import '../providers/download_state_provider.dart';
import '../providers/pending_upload_provider.dart';
import '../providers/camera_capture_provider.dart';
import '../providers/download_path_provider.dart';
import '../services/android_apk_installer_service.dart';
import '../services/android_folder_opener_service.dart';
import '../services/webdav_service.dart';
import '../utils/date_time_utils.dart';
import '../utils/native_drop_task.dart';
import '../utils/remote_file_drag_payload.dart';
import '../utils/share_file_paths.dart';
import '../utils/windows_drag_paths.dart';
import '../widgets/file_swipe_selector.dart';
import '../widgets/server_list_panel.dart';
import '../widgets/storage_usage_widget.dart';
import 'file_preview_screen.dart';
import 'pending_upload_screen.dart';
import 'transfer_queue_screen.dart';

/// File Depot screen for uploading and downloading files via WebDAV.
class FileDepotScreen extends ConsumerStatefulWidget {
  const FileDepotScreen({super.key, this.isActive = true});

  /// IndexedStack keeps the screen alive; inactive tabs must not intercept Back.
  final bool isActive;

  @override
  ConsumerState<FileDepotScreen> createState() => _FileDepotScreenState();
}

class _FileDepotScreenState extends ConsumerState<FileDepotScreen> {
  static const _storageLeadingWidth = 144.0;

  final _scrollController = ScrollController();
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  bool _isFileSearchOpen = false;
  final Set<String> _selectedFileKeys = <String>{};
  String? _lastSelectedFileKey;
  String? _hoveredWindowsDropKey;
  String? _activeWindowsDragKey;
  bool _fabVisible = true;

  bool get _usesMouseDrags {
    final platform = Theme.of(context).platform;
    return platform == TargetPlatform.windows ||
        platform == TargetPlatform.linux ||
        platform == TargetPlatform.macOS;
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    Future.microtask(_initialLoad);
  }

  Future<void> _initialLoad() async {
    final connectionStatus = ref.read(filesConnectionStatusProvider);
    if (connectionStatus.state == WebDavConnectionState.connected) {
      ref.read(fileListProvider.notifier).refresh();
    }
  }

  void _onScroll() {
    final direction = _scrollController.position.userScrollDirection;
    if (direction == ScrollDirection.reverse && _fabVisible) {
      setState(() => _fabVisible = false);
    } else if (direction == ScrollDirection.forward && !_fabVisible) {
      setState(() => _fabVisible = true);
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  String _remotePathForFile(RemoteFile file) {
    final currentPath = ref.read(fileListProvider).currentPath;
    return currentPath.isEmpty ? file.name : '$currentPath/${file.name}';
  }

  String _fileSelectionKey(RemoteFile file) => _remotePathForFile(file);

  String get _currentUploadBasePath {
    final path = ref.read(fileListProvider).currentPath;
    return path.isEmpty ? '/RemoteSend/Files' : '/RemoteSend/Files/$path';
  }

  List<RemoteFile> _itemsForMove(RemoteFile file) {
    final files = ref.read(fileListProvider).files;
    if (_isFileSelected(file)) {
      final selected = files.where(_isFileSelected).toList();
      if (selected.isNotEmpty) return selected;
    }
    return [file];
  }

  /// Menu actions always operate on the visible selection, even if the menu
  /// was opened from an unselected row. Rename is the only single-row action.
  List<RemoteFile> _itemsForMenuAction(RemoteFile file) {
    final selected = ref
        .read(fileListProvider)
        .files
        .where(_isFileSelected)
        .toList();
    return selected.isEmpty ? [file] : selected;
  }

  bool _isFileSelected(RemoteFile file) {
    return _selectedFileKeys.contains(_fileSelectionKey(file));
  }

  void _toggleFileSelection(RemoteFile file, bool selected) {
    final key = _fileSelectionKey(file);
    setState(() {
      if (selected) {
        _selectedFileKeys.add(key);
        _lastSelectedFileKey = key;
      } else {
        _selectedFileKeys.remove(key);
        if (_lastSelectedFileKey == key) {
          _lastSelectedFileKey = _selectedFileKeys.isEmpty
              ? null
              : _selectedFileKeys.last;
        }
      }
    });
  }

  void _selectFileRange(RemoteFile file) {
    final files = _filterFiles(ref.read(fileListProvider).files);
    final key = _fileSelectionKey(file);
    final target = files.indexWhere((item) => _fileSelectionKey(item) == key);
    if (target < 0) return;
    final anchorKey = _selectedFileKeys.contains(_lastSelectedFileKey)
        ? _lastSelectedFileKey
        : (_selectedFileKeys.isEmpty ? null : _selectedFileKeys.last);
    final anchor = anchorKey == null
        ? -1
        : files.indexWhere((item) => _fileSelectionKey(item) == anchorKey);
    setState(() {
      if (anchor < 0) {
        _selectedFileKeys.add(key);
      } else {
        final first = anchor < target ? anchor : target;
        final last = anchor > target ? anchor : target;
        for (var index = first; index <= last; index++) {
          _selectedFileKeys.add(_fileSelectionKey(files[index]));
        }
      }
      _lastSelectedFileKey = key;
    });
  }

  List<RemoteFile> _filterFiles(Iterable<RemoteFile> files) {
    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) return files.toList();
    return files
        .where((file) => file.name.toLowerCase().contains(query))
        .toList();
  }

  void _openFileSearch() {
    setState(() => _isFileSearchOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isFileSearchOpen) _searchFocusNode.requestFocus();
    });
  }

  void _closeFileSearch() {
    _searchFocusNode.unfocus();
    _searchController.clear();
    if (_isFileSearchOpen) setState(() => _isFileSearchOpen = false);
  }

  void _onFileSearchChanged(String _) => setState(() {});

  void _clearFileSelection() {
    if (_selectedFileKeys.isEmpty) return;
    setState(() {
      _selectedFileKeys.clear();
      _lastSelectedFileKey = null;
    });
  }

  void _removeSelectedKeys(Iterable<String> keys) {
    setState(() {
      _selectedFileKeys.removeAll(keys);
      if (!_selectedFileKeys.contains(_lastSelectedFileKey)) {
        _lastSelectedFileKey = _selectedFileKeys.isEmpty
            ? null
            : _selectedFileKeys.last;
      }
    });
  }

  Future<void> _openDownloadLocation({String? directory}) async {
    final l10n = AppLocalizations.of(context)!;
    final opener = ref.read(openLocalDirectoryProvider);
    try {
      if (directory == null) {
        final server = ref.read(activeFilesServerProvider);
        if (server == null) return;
        directory = await ref
            .read(downloadPathServiceProvider)
            .serverDirectory(
              configuredDirectory:
                  ref.read(configProvider).valueOrNull?.downloadLocation ?? '',
              server: server,
            );
      }
      if (!await opener(directory) && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.openFileFolderNotSupported)),
        );
      }
    } on SelectedFolderOpenerUnavailable {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.androidFolderOpenerUnavailable)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.failedToOpenFolder(e.toString())),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Widget _buildStorageUsage(AppLocalizations l10n, ServerConfig? server) {
    return StorageUsageWidget(
      provider: filesStorageUsageProvider,
      clearDescription: l10n.clearAllFiles(server?.name ?? ''),
      onClear: () async {
        final service = ref.read(webDavFilesServiceProvider);
        final result = await service.clearAllFiles();
        if (result.isSuccess) {
          ref.read(fileListProvider.notifier).refresh();
        }
        return result.isSuccess;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isConfigured = ref.watch(isFilesConfiguredProvider);
    final connectionStatus = ref.watch(filesConnectionStatusProvider);
    final fileListState = ref.watch(fileListProvider);
    final activeServer = ref.watch(activeFilesServerProvider);
    final servers = ref.watch(enabledServersProvider);
    final pendingFiles = ref.watch(pendingUploadProvider);
    final cameraSupported = ref.watch(cameraSupportedProvider);
    final cameraBusy = ref.watch(
      cameraCaptureProvider.select((state) => state.isBusy),
    );

    // Show pending upload page if there are files waiting
    if (pendingFiles.filePaths.isNotEmpty || pendingFiles.isSubmitting) {
      return _buildPendingUploadView(l10n);
    }

    final isConnected =
        connectionStatus.state == WebDavConnectionState.connected;
    final isConnecting =
        connectionStatus.state == WebDavConnectionState.connecting;
    final canOperate = isConfigured && (isConnected || isConnecting);

    ref.listen(filesConnectionStatusProvider, (prev, next) {
      if (prev?.state != WebDavConnectionState.connected &&
          next.state == WebDavConnectionState.connected) {
        ref.read(fileListProvider.notifier).refresh();
      }
    });

    return LayoutBuilder(
      builder: (context, constraints) {
        final showServerList =
            servers.length > 1 && constraints.maxWidth >= 650;
        final supportsFileSharing =
            Theme.of(context).platform == TargetPlatform.android;
        final selectedFiles = fileListState.files
            .where(_isFileSelected)
            .toList();
        final selectedShareableFiles =
            supportsFileSharing &&
                selectedFiles.isNotEmpty &&
                selectedFiles.every((file) => !file.isDirectory)
            ? selectedFiles
            : const <RemoteFile>[];

        return Scaffold(
          appBar: AppBar(
            automaticallyImplyLeading: false,
            centerTitle: true,
            leading: canOperate && !_isFileSearchOpen
                ? _buildStorageUsage(l10n, activeServer)
                : null,
            leadingWidth: canOperate && !_isFileSearchOpen
                ? _storageLeadingWidth
                : 0,
            titleSpacing: _isFileSearchOpen ? 0 : 16,
            backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
            surfaceTintColor: Colors.transparent,
            title: _isFileSearchOpen
                ? SizedBox(
                    key: const ValueKey('file-search-box'),
                    width: double.infinity,
                    child: TextField(
                      key: const ValueKey('file-search-field'),
                      controller: _searchController,
                      focusNode: _searchFocusNode,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      onChanged: _onFileSearchChanged,
                      decoration: InputDecoration(
                        hintText: l10n.searchFiles,
                        prefixIcon: const Icon(Icons.search),
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 40,
                        ),
                        suffixIcon: IconButton(
                          tooltip: _searchController.text.isEmpty
                              ? l10n.closeSearch
                              : l10n.clearSearch,
                          icon: Icon(
                            _searchController.text.isEmpty
                                ? Icons.close
                                : Icons.clear,
                          ),
                          onPressed: () {
                            if (_searchController.text.isEmpty) {
                              _closeFileSearch();
                            } else {
                              _searchController.clear();
                              _onFileSearchChanged('');
                              _searchFocusNode.requestFocus();
                            }
                          },
                        ),
                        suffixIconConstraints: const BoxConstraints(
                          minWidth: 40,
                        ),
                        border: InputBorder.none,
                        isDense: true,
                      ),
                    ),
                  )
                : _selectedFileKeys.isNotEmpty
                ? Text(l10n.selectedItems(_selectedFileKeys.length))
                : canOperate
                ? IconButton(
                    key: const ValueKey('file-search-button'),
                    onPressed: _openFileSearch,
                    icon: const Icon(Icons.search),
                    tooltip: l10n.searchFiles,
                  )
                : null,
            actions: [
              // Server selector
              if (servers.isNotEmpty)
                _buildServerSelector(l10n, activeServer, servers),
              if (selectedShareableFiles.isNotEmpty)
                IconButton(
                  onPressed: () => _shareFiles(l10n, selectedShareableFiles),
                  icon: const Icon(Icons.share_outlined),
                  tooltip: l10n.shareFiles,
                ),
              if (_selectedFileKeys.isNotEmpty)
                IconButton(
                  onPressed: _clearFileSelection,
                  icon: const Icon(Icons.deselect),
                  tooltip: l10n.clearSelection,
                ),
              // Open download folder button
              if (activeServer != null)
                IconButton(
                  onPressed: _openDownloadLocation,
                  icon: const Icon(Icons.folder_open),
                  tooltip: l10n.openDownloadFolder,
                ),
              IconButton(
                onPressed: canOperate && !fileListState.isLoading
                    ? () => ref.read(fileListProvider.notifier).refresh()
                    : null,
                icon: fileListState.isLoading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh),
                tooltip: l10n.refresh,
              ),
            ],
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: showServerList ? 846 : 630),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (showServerList)
                    ServerListPanel(
                      l10n: l10n,
                      servers: servers,
                      activeServer: activeServer,
                      onServerSelected: _switchFilesServer,
                      onFileDropped: _uploadDroppedItemsToServer,
                      useNativeDragAndDrop: ref.read(
                        windowsNativeDragAndDropSupportedProvider,
                      ),
                    ),
                  Expanded(
                    child: Column(
                      children: [
                        // A selected file tab consumes Back without shifting rows.
                        if (widget.isActive &&
                            (_selectedFileKeys.isNotEmpty || _isFileSearchOpen))
                          PopScope<void>(
                            canPop: false,
                            onPopInvokedWithResult: (didPop, _) {
                              if (!didPop) {
                                if (_isFileSearchOpen) {
                                  _closeFileSearch();
                                } else {
                                  _clearFileSelection();
                                }
                              }
                            },
                            child: const SizedBox.shrink(),
                          ),
                        // Connection warning banner
                        if (!canOperate)
                          _buildWarningBanner(
                            l10n,
                            isConfigured,
                            connectionStatus.state,
                          ),

                        // Status indicator (always visible)
                        _buildStatusIndicator(l10n),

                        // Error message
                        if (fileListState.error != null)
                          _buildErrorCard(fileListState.error!),

                        // File list
                        Expanded(
                          child: _buildFileList(
                            l10n,
                            fileListState,
                            canOperate,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          floatingActionButtonLocation:
              FloatingActionButtonLocation.centerFloat,
          floatingActionButton: canOperate || (cameraSupported && isConfigured)
              ? IgnorePointer(
                  ignoring: !_fabVisible || cameraBusy,
                  child: AnimatedSlide(
                    offset: _fabVisible ? Offset.zero : const Offset(0, 1.5),
                    duration: const Duration(milliseconds: 200),
                    child: SizedBox(
                      width: MediaQuery.sizeOf(context).width,
                      child: Padding(
                        padding: EdgeInsets.only(
                          left: MediaQuery.paddingOf(context).left + 16,
                          right: MediaQuery.paddingOf(context).right + 16,
                        ),
                        child: Row(
                          children: [
                            if (canOperate)
                              Tooltip(
                                message: l10n.createFolder,
                                preferBelow: false,
                                verticalOffset: 36,
                                child: FloatingActionButton(
                                  heroTag: 'create-folder',
                                  tooltip: null,
                                  onPressed: () => _createFolder(l10n),
                                  child: const Icon(Icons.create_new_folder),
                                ),
                              ),
                            const Spacer(),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (canOperate &&
                                    (Platform.isWindows ||
                                        Platform.isMacOS ||
                                        Platform.isLinux)) ...[
                                  Tooltip(
                                    message: l10n.pasteClipboardFiles,
                                    preferBelow: false,
                                    verticalOffset: 36,
                                    child: FloatingActionButton(
                                      heroTag: 'paste-clipboard',
                                      tooltip: null,
                                      onPressed: _pasteClipboardFiles,
                                      child: const Icon(Icons.content_paste),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                ],
                                if (cameraSupported && isConfigured) ...[
                                  Tooltip(
                                    message: l10n.takePhoto,
                                    preferBelow: false,
                                    verticalOffset: 36,
                                    child: FloatingActionButton(
                                      heroTag: 'camera',
                                      tooltip: null,
                                      onPressed: cameraBusy
                                          ? null
                                          : () => ref
                                                .read(
                                                  cameraCaptureProvider
                                                      .notifier,
                                                )
                                                .capture(),
                                      child: const Icon(
                                        Icons.camera_alt_outlined,
                                      ),
                                    ),
                                  ),
                                  if (canOperate) const SizedBox(width: 12),
                                ],
                                if (canOperate) ...[
                                  Tooltip(
                                    message: l10n.folder,
                                    preferBelow: false,
                                    verticalOffset: 36,
                                    child: FloatingActionButton(
                                      heroTag: 'folder',
                                      tooltip: null,
                                      onPressed: _pickAndUploadFolder,
                                      child: const Icon(Icons.folder),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Tooltip(
                                    message: l10n.file,
                                    preferBelow: false,
                                    verticalOffset: 36,
                                    child: FloatingActionButton(
                                      heroTag: 'file',
                                      tooltip: null,
                                      onPressed: _pickAndUploadFiles,
                                      child: const Icon(
                                        Icons.insert_drive_file,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                )
              : null,
        );
      },
    );
  }

  Future<void> _switchFilesServer(ServerConfig server) async {
    if (server.id == ref.read(activeFilesServerProvider)?.id) return;
    _closeFileSearch();
    _clearFileSelection();

    await ref.read(configProvider.notifier).switchFilesServer(server.id);
    if (!mounted) return;
    await ref.read(filesConnectionStatusProvider.notifier).testConnection();
  }

  Widget _buildServerSelector(
    AppLocalizations l10n,
    ServerConfig? activeServer,
    List<ServerConfig> servers,
  ) {
    return PopupMenuButton<String>(
      key: const ValueKey('file-server-selector'),
      tooltip: l10n.switchServer,
      icon: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (activeServer != null && activeServer.emoji.isNotEmpty)
            Text(activeServer.emoji, style: const TextStyle(fontSize: 16))
          else
            Icon(
              Icons.cloud,
              size: 18,
              color: activeServer != null
                  ? Theme.of(context).colorScheme.primary
                  : Colors.grey,
            ),
          const SizedBox(width: 2),
          const Icon(Icons.arrow_drop_down, size: 16),
        ],
      ),
      onSelected: (serverId) {
        final server = servers.firstWhere((server) => server.id == serverId);
        _switchFilesServer(server);
      },
      itemBuilder: (context) => servers.map((server) {
        final isActive = server.id == activeServer?.id;
        return PopupMenuItem<String>(
          value: server.id,
          child: Row(
            children: [
              Icon(
                isActive ? Icons.check_circle : Icons.circle_outlined,
                size: 18,
                color: isActive ? Theme.of(context).colorScheme.primary : null,
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 24,
                child: server.emoji.isNotEmpty
                    ? Text(
                        server.emoji,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 16),
                      )
                    : Icon(
                        Icons.cloud,
                        size: 18,
                        color: Theme.of(context).colorScheme.primary,
                      ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  server.name,
                  style: TextStyle(
                    fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildPendingUploadView(AppLocalizations l10n) {
    return const PendingUploadScreen();
  }

  Widget _buildWarningBanner(
    AppLocalizations l10n,
    bool isConfigured,
    WebDavConnectionState connectionState,
  ) {
    String message;
    IconData icon;

    if (!isConfigured) {
      message = l10n.configureWebDavToUseFileDepot;
      icon = Icons.settings;
    } else if (connectionState == WebDavConnectionState.error) {
      message = l10n.notConnectedTestInSettings;
      icon = Icons.cloud_off;
    } else {
      return const SizedBox.shrink();
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: Colors.orange.withAlpha(30),
      child: Row(
        children: [
          Icon(icon, color: Colors.orange, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: const TextStyle(color: Colors.orange)),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusIndicator(AppLocalizations l10n) {
    final queueState = ref.watch(uploadQueueProvider);
    final downloadState = ref.watch(downloadStateProvider);
    final isUploading = queueState.isProcessing;
    final isDownloading = downloadState.isDownloading;
    final isActive = isUploading || isDownloading;

    // Determine status text and icon
    String statusText;
    IconData statusIcon;
    double progress;
    String? speedText;

    if (isDownloading) {
      if (downloadState.isFolderDownload) {
        statusText = l10n.downloadingFileWithProgress(
          downloadState.fileName ?? '',
          downloadState.currentFileIndex,
          downloadState.totalFiles,
        );
      } else {
        statusText = l10n.downloadingFile(downloadState.fileName ?? '');
      }
      statusIcon = Icons.download;
      progress = downloadState.progress;
      if (downloadState.currentSpeed > 0) {
        speedText = downloadState.displaySpeed;
      }
    } else if (isUploading) {
      final currentItem = queueState.currentItem;
      if (currentItem != null) {
        statusText = l10n.uploadingFile(
          currentItem.fileName,
          queueState.completedCount + 1,
          queueState.items.length,
        );
        progress = queueState.overallProgress;
      } else {
        statusText = l10n.uploadingEllipsis;
        progress = queueState.overallProgress;
      }
      statusIcon = Icons.upload;
      if (queueState.currentSpeed > 0) {
        speedText = queueState.displaySpeed;
      }
    } else if (queueState.items.isNotEmpty) {
      final fc = queueState.failedCount;
      if (fc > 0) {
        statusText =
            '${l10n.filesUploaded(queueState.completedCount, queueState.items.length)} ($fc failed)';
        statusIcon = Icons.warning_amber;
      } else {
        statusText = l10n.filesUploaded(
          queueState.completedCount,
          queueState.items.length,
        );
        statusIcon = Icons.check_circle;
      }
      progress = 1.0;
    } else if (downloadState.items.isNotEmpty && !downloadState.isDownloading) {
      final isFailed = downloadState.error != null;
      if (isFailed) {
        statusText = downloadState.error ?? l10n.downloadFailed;
        statusIcon = Icons.error;
      } else {
        statusText = l10n.filesDownloaded(
          downloadState.completedCount,
          downloadState.items.length,
        );
        statusIcon = Icons.check_circle;
      }
      progress = 1.0;
    } else {
      statusText = l10n.idle;
      statusIcon = Icons.hourglass_empty;
      progress = 0;
    }

    return InkWell(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => const TransferQueueScreen()),
        );
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        color: isActive
            ? Theme.of(context).colorScheme.primaryContainer
            : Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(
                  statusIcon,
                  size: 20,
                  color: isActive
                      ? Theme.of(context).colorScheme.onPrimaryContainer
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    statusText,
                    style: TextStyle(
                      color: isActive
                          ? Theme.of(context).colorScheme.onPrimaryContainer
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (isActive) ...[
                  if (speedText != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Text(
                        speedText,
                        style: TextStyle(
                          color: Theme.of(
                            context,
                          ).colorScheme.onPrimaryContainer,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  Text(
                    '${(progress * 100).toStringAsFixed(0)}%',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right,
                  size: 20,
                  color: isActive
                      ? Theme.of(context).colorScheme.onPrimaryContainer
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ],
            ),
            if (isActive) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(value: progress),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildErrorCard(String error) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Card(
        color: Colors.red.withAlpha(25),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              const Icon(Icons.error, color: Colors.red, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(error, style: const TextStyle(color: Colors.red)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFileList(
    AppLocalizations l10n,
    FileListState fileListState,
    bool canOperate,
  ) {
    if (!canOperate) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.cloud_off, size: 64, color: Colors.grey),
            const SizedBox(height: 16),
            Text(l10n.connectToWebDavToViewFiles),
          ],
        ),
      );
    }

    if (fileListState.isLoading && fileListState.files.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (fileListState.files.isEmpty &&
        fileListState.isAtRoot &&
        _searchController.text.trim().isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.folder_open,
              size: 64,
              color: Theme.of(context).colorScheme.outline,
            ),
            const SizedBox(height: 16),
            Text(
              fileListState.isAtRoot ? l10n.noFilesYet : l10n.emptyFolder,
              style: TextStyle(
                color: Theme.of(context).colorScheme.outline,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              fileListState.isAtRoot
                  ? l10n.tapFileOrFolderToUpload
                  : l10n.thisFolderIsEmpty,
              style: TextStyle(color: Theme.of(context).colorScheme.outline),
            ),
          ],
        ),
      );
    }

    final downloadCache = ref.watch(downloadCacheProvider);
    final visibleFiles = _filterFiles(fileListState.files);
    final parentRowCount = fileListState.isAtRoot ? 0 : 1;
    final contentRowCount = visibleFiles.isEmpty ? 1 : visibleFiles.length;

    final list = RefreshIndicator(
      onRefresh: () => ref.read(fileListProvider.notifier).refresh(),
      child: ListView.builder(
        controller: _scrollController,
        padding: const EdgeInsets.only(bottom: 80),
        itemCount: parentRowCount + contentRowCount,
        itemBuilder: (context, index) {
          if (!fileListState.isAtRoot && index == 0) {
            return _buildParentDirectoryItem(l10n, fileListState);
          }
          if (visibleFiles.isEmpty) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Center(
                child: Text(
                  _searchController.text.trim().isEmpty
                      ? l10n.thisFolderIsEmpty
                      : l10n.noSearchResults,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.outline,
                  ),
                ),
              ),
            );
          }

          final fileIndex = fileListState.isAtRoot ? index : index - 1;
          final file = visibleFiles[fileIndex];
          return _buildFileItem(l10n, file, downloadCache);
        },
      ),
    );
    // On Windows, a short left-button vertical swipe scrolls just like a
    // finger swipe. The delayed OLE drag recognizer wins only after a hold.
    if (Theme.of(context).platform != TargetPlatform.windows) return list;
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(
        dragDevices: {
          ...ScrollConfiguration.of(context).dragDevices,
          PointerDeviceKind.mouse,
        },
      ),
      child: list,
    );
  }

  Widget _buildParentDirectoryItem(
    AppLocalizations l10n,
    FileListState fileListState,
  ) {
    final parts = fileListState.currentPath.split('/');
    parts.removeLast();
    final parentPath = parts.join('/');
    final item = ListTile(
      leading: const Icon(Icons.subdirectory_arrow_left),
      title: const Text('..', style: TextStyle(fontWeight: FontWeight.bold)),
      onTap: () {
        _searchController.clear();
        _clearFileSelection();
        ref.read(fileListProvider.notifier).navigateUp();
      },
    );

    if (ref.read(windowsNativeDragAndDropSupportedProvider)) {
      final dropKey = 'parent:$parentPath';
      return _buildWindowsDropRegion(
        highlightKey: dropKey,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: _hoveredWindowsDropKey == dropKey
              ? BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.primaryContainer.withAlpha(180),
                  borderRadius: BorderRadius.circular(8),
                )
              : null,
          child: item,
        ),
        canAccept: (_) => true,
        onAccept: (files) => _moveRemoteFilesToFolder(l10n, files, parentPath),
      );
    }

    return DragTarget<RemoteFile>(
      onWillAcceptWithDetails: (details) => true,
      onAcceptWithDetails: (details) =>
          _moveItemsToFolder(l10n, details.data, parentPath),
      builder: (context, candidateData, rejectedData) {
        return AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: candidateData.isNotEmpty
              ? BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.primaryContainer.withAlpha(180),
                  borderRadius: BorderRadius.circular(8),
                )
              : null,
          child: item,
        );
      },
    );
  }

  Widget _buildFileItem(
    AppLocalizations l10n,
    RemoteFile file,
    DownloadCacheState downloadCache,
  ) {
    final isDirectory = file.isDirectory;
    final isSelected = _isFileSelected(file);
    final colors = Theme.of(context).colorScheme;

    final item = GestureDetector(
      onSecondaryTapDown: (details) =>
          _showContextMenu(l10n, details.globalPosition, file),
      child: ListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        selected: isSelected,
        selectedColor: colors.onPrimaryContainer,
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: isDirectory
                ? colors.primaryContainer
                : colors.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            isDirectory ? Icons.folder : _getFileIcon(file.name),
            color: isSelected
                ? colors.onPrimaryContainer
                : (isDirectory ? colors.primary : null),
            size: 22,
          ),
        ),
        title: Text(file.name, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          _buildSubtitle(l10n, file, downloadCache),
          style: TextStyle(
            color: isSelected ? colors.onPrimaryContainer : colors.outline,
            fontSize: 12,
          ),
        ),
        trailing: PopupMenuButton<String>(
          key: ValueKey('file-actions-${_fileSelectionKey(file)}'),
          onSelected: (value) => _handleFileAction(l10n, value, file),
          itemBuilder: (context) => _buildFileMenuItems(l10n, file),
        ),
        // Only Windows uses a delayed draggable. Its own recognizer must win
        // the long press; the Linux/macOS selection gesture stays unchanged.
        onLongPress:
            _usesMouseDrags &&
                Theme.of(context).platform != TargetPlatform.windows
            ? () => _toggleFileSelection(file, !_isFileSelected(file))
            : null,
        onTap: () {
          final keyboard = HardwareKeyboard.instance;
          if (keyboard.isShiftPressed) {
            _selectFileRange(file);
          } else if (_selectedFileKeys.isNotEmpty ||
              keyboard.isControlPressed ||
              keyboard.isMetaPressed) {
            _toggleFileSelection(file, !_isFileSelected(file));
          } else if (isDirectory) {
            _searchController.clear();
            ref.read(fileListProvider.notifier).navigateToFolder(file.name);
          } else {
            _openFile(l10n, file);
          }
        },
      ),
    );
    final swipeableItem = FileSwipeSelector(
      key: ValueKey('file-swipe-${_fileSelectionKey(file)}'),
      onSwipe: () => _selectFileRange(file),
      child: AnimatedContainer(
        key: ValueKey('file-row-${_fileSelectionKey(file)}'),
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          color: isSelected ? colors.primaryContainer : Colors.transparent,
        ),
        child: item,
      ),
    );

    final useNativeWindowsDrag = ref.read(
      windowsNativeDragAndDropSupportedProvider,
    );
    final draggable = useNativeWindowsDrag
        ? DragItemWidget(
            dragItemProvider: (request) =>
                _provideWindowsDragItem(l10n, file, request.session),
            // CF_HDROP points at a cached local file. Never allow an external
            // target to MOVE that cache entry away; internal folder drops use
            // the copy effect but still perform the remote move explicitly.
            allowedOperations: () => const [DropOperation.copy],
            dragBuilder: (context, child) => _buildDragFeedback(l10n, file),
            child: DraggableWidget(
              onDragConfiguration: _expandWindowsDragConfiguration,
              child: Opacity(
                opacity: _activeWindowsDragKey == _fileSelectionKey(file)
                    ? 0.35
                    : 1,
                child: swipeableItem,
              ),
            ),
          )
        : _usesMouseDrags &&
              Theme.of(context).platform != TargetPlatform.windows
        ? Draggable<RemoteFile>(
            data: file,
            feedback: _buildDragFeedback(l10n, file),
            childWhenDragging: Opacity(opacity: 0.35, child: swipeableItem),
            child: swipeableItem,
          )
        : LongPressDraggable<RemoteFile>(
            data: file,
            feedback: _buildDragFeedback(l10n, file),
            childWhenDragging: Opacity(opacity: 0.35, child: swipeableItem),
            child: swipeableItem,
            onDragStarted: () {
              if (_selectedFileKeys.isEmpty) _toggleFileSelection(file, true);
            },
          );

    if (!isDirectory) return draggable;

    if (useNativeWindowsDrag) {
      final currentPath = ref.read(fileListProvider).currentPath;
      final destinationPath = currentPath.isEmpty
          ? file.name
          : '$currentPath/${file.name}';
      final dropKey = 'folder:${_remotePathForFile(file)}';
      return _buildWindowsDropRegion(
        highlightKey: dropKey,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: _hoveredWindowsDropKey == dropKey
              ? BoxDecoration(
                  color: colors.primaryContainer.withAlpha(180),
                  borderRadius: BorderRadius.circular(8),
                )
              : null,
          child: draggable,
        ),
        canAccept: (files) => !files.any((source) => source.name == file.name),
        onAccept: (files) =>
            _moveRemoteFilesToFolder(l10n, files, destinationPath),
      );
    }

    return DragTarget<RemoteFile>(
      onWillAcceptWithDetails: (details) =>
          !_itemsForMove(details.data).any((item) => item.name == file.name),
      onAcceptWithDetails: (details) =>
          _moveDraggedFileToFolder(l10n, details.data, file),
      builder: (context, candidateData, rejectedData) {
        return AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: candidateData.isNotEmpty
              ? BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.primaryContainer.withAlpha(180),
                  borderRadius: BorderRadius.circular(8),
                )
              : null,
          child: draggable,
        );
      },
    );
  }

  Future<DragItem?> _provideWindowsDragItem(
    AppLocalizations l10n,
    RemoteFile file,
    DragSession session,
  ) async {
    _trackWindowsDragSession(session, file);
    final server = ref.read(activeFilesServerProvider);
    if (server == null) return null;
    final items = _itemsForMove(file);
    if (items.isEmpty) return null;

    await ref.read(downloadCacheProvider.notifier).ready;
    if (!mounted) return null;
    final currentPath = ref.read(fileListProvider).currentPath;
    final configuredDirectory =
        ref.read(configProvider).valueOrNull?.downloadLocation ?? '';
    final payload = createRemoteFileDragPayload(items);
    final paths = _windowsDragPaths(
      l10n: l10n,
      files: [items.first],
      server: server,
      currentPath: currentPath,
      configuredDirectory: configuredDirectory,
    );
    return _createWindowsRemoteDragItem(
      file: items.first,
      payload: payload,
      paths: paths,
      index: 0,
    );
  }

  WindowsDragPaths _windowsDragPaths({
    required AppLocalizations l10n,
    required List<RemoteFile> files,
    required ServerConfig server,
    required String currentPath,
    required String configuredDirectory,
  }) {
    final cache = ref.read(downloadCacheProvider);
    return WindowsDragPaths(
      cachedPaths: [
        for (final file in files)
          cache.localPathFor(serverId: server.id, file: file),
      ],
      ensureLocalCopy: (index) async {
        final localPath = await _ensureLocalCopy(
          l10n,
          files[index],
          server: server,
          currentPath: currentPath,
          configuredDirectory: configuredDirectory,
          showDownloadNotification: false,
        );
        if (localPath == null && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.dragFilePrepareFailed(files[index].name)),
              backgroundColor: Colors.red,
            ),
          );
        }
        return localPath;
      },
    );
  }

  DragItem _createWindowsRemoteDragItem({
    required RemoteFile file,
    required Object payload,
    required WindowsDragPaths paths,
    required int index,
  }) {
    final dragItem = DragItem(suggestedName: file.name, localData: payload);
    if (!file.isDirectory) {
      final mimeType = lookupMimeType(file.name) ?? 'application/octet-stream';
      // Keep file contents virtual: internal DropRegions only read localData,
      // so they never trigger a download while moving a file inside RemoteSend.
      dragItem.addVirtualFile(
        format: SimpleFileFormat(
          windowsFormats: [mimeType],
          mimeTypes: [mimeType],
        ),
        storageSuggestion: VirtualFileStorage.temporaryFile,
        provider: (sinkProvider, progress) {
          unawaited(
            _writeWindowsVirtualFile(
              paths: paths,
              index: index,
              sinkProvider: sinkProvider,
              progress: progress,
            ),
          );
        },
      );
      addWindowsDragPathFormats(
        item: dragItem,
        paths: paths,
        index: index,
        includeText: index == 0,
      );
    }
    return dragItem;
  }

  Future<void> _writeWindowsVirtualFile({
    required WindowsDragPaths paths,
    required int index,
    required VirtualFileEventSinkProvider sinkProvider,
    required WriteProgress progress,
  }) async {
    EventSink? sink;
    var sinkClosed = false;
    try {
      final localFile = File(await paths.ensureAt(index));
      final fileSize = await localFile.length();
      sink = sinkProvider(fileSize: fileSize);
      var sent = 0;
      await for (final chunk in localFile.openRead()) {
        sink.add(chunk);
        sent += chunk.length;
        if (fileSize > 0) {
          progress.updateProgress((sent / fileSize).clamp(0.0, 1.0));
        }
      }
      if (fileSize == 0) progress.updateProgress(1);
      sink.close();
      sinkClosed = true;
    } catch (error, stackTrace) {
      sink ??= sinkProvider(fileSize: 0);
      if (!sinkClosed) {
        sink.addError(error, stackTrace);
        sink.close();
      }
    }
  }

  DragConfiguration? _expandWindowsDragConfiguration(
    DragConfiguration configuration,
    DragSession session,
  ) {
    if (configuration.items.isEmpty) return null;
    final first = configuration.items.first;
    final files = remoteFilesFromDragPayload(first.item.localData);
    if (files == null) return configuration;
    final externalFiles = files.where((file) => !file.isDirectory).toList();
    if (externalFiles.isEmpty ||
        (files.length == 1 && externalFiles.length == 1)) {
      return configuration;
    }

    final server = ref.read(activeFilesServerProvider);
    if (server == null) return null;
    final currentPath = ref.read(fileListProvider).currentPath;
    final configuredDirectory =
        ref.read(configProvider).valueOrNull?.downloadLocation ?? '';
    final l10n = AppLocalizations.of(context)!;
    final paths = _windowsDragPaths(
      l10n: l10n,
      files: externalFiles,
      server: server,
      currentPath: currentPath,
      configuredDirectory: configuredDirectory,
    );
    final dragItems = <DragConfigurationItem>[];
    for (var index = 0; index < externalFiles.length; index++) {
      final file = externalFiles[index];
      final item = _createWindowsRemoteDragItem(
        file: file,
        payload: first.item.localData!,
        paths: paths,
        index: index,
      );
      dragItems.add(
        DragConfigurationItem(
          item: item,
          image: first.image,
          liftImage: first.liftImage,
        ),
      );
    }
    return DragConfiguration(
      items: dragItems,
      allowedOperations: configuration.allowedOperations,
      options: configuration.options,
    );
  }

  void _trackWindowsDragSession(DragSession session, RemoteFile file) {
    final dragKey = _fileSelectionKey(file);
    void updateDragging() {
      if (!mounted) return;
      final nextKey = session.dragging.value ? dragKey : null;
      if (_activeWindowsDragKey != nextKey) {
        setState(() => _activeWindowsDragKey = nextKey);
        if (nextKey != null && _selectedFileKeys.isEmpty) {
          _toggleFileSelection(file, true);
        }
      }
    }

    void onCompleted() {
      session.dragging.removeListener(updateDragging);
      session.dragCompleted.removeListener(onCompleted);
      if (mounted && _activeWindowsDragKey == dragKey) {
        setState(() => _activeWindowsDragKey = null);
      }
    }

    session.dragging.addListener(updateDragging);
    session.dragCompleted.addListener(onCompleted);
  }

  Widget _buildWindowsDropRegion({
    required Widget child,
    required bool Function(List<RemoteFile>) canAccept,
    required Future<void> Function(List<RemoteFile>) onAccept,
    String? highlightKey,
  }) {
    List<RemoteFile>? filesFor(DropSession session) {
      if (session.items.isEmpty) return null;
      return remoteFilesFromDragPayload(session.items.first.localData);
    }

    return DropRegion(
      formats: const [],
      onDropOver: (event) {
        final files = filesFor(event.session);
        return files != null && canAccept(files)
            ? DropOperation.copy
            : DropOperation.none;
      },
      onDropEnter: highlightKey == null
          ? null
          : (_) {
              if (_hoveredWindowsDropKey != highlightKey && mounted) {
                setState(() => _hoveredWindowsDropKey = highlightKey);
              }
            },
      onDropLeave: highlightKey == null
          ? null
          : (_) {
              if (_hoveredWindowsDropKey == highlightKey && mounted) {
                setState(() => _hoveredWindowsDropKey = null);
              }
            },
      onDropEnded: highlightKey == null
          ? null
          : (_) {
              if (_hoveredWindowsDropKey == highlightKey && mounted) {
                setState(() => _hoveredWindowsDropKey = null);
              }
            },
      onPerformDrop: (event) async {
        final files = filesFor(event.session);
        if (files != null && canAccept(files)) {
          runAfterNativeDrop(
            () => onAccept(files),
            onError: (error, _) {
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      AppLocalizations.of(context)?.error(error.toString()) ??
                          error.toString(),
                    ),
                    backgroundColor: Colors.red,
                  ),
                );
              }
            },
          );
        }
      },
      child: child,
    );
  }

  Widget _buildDragFeedback(AppLocalizations l10n, RemoteFile file) {
    final itemCount = _itemsForMove(file).length;
    final frontCard = _buildDragCard(
      l10n,
      file,
      itemCount: itemCount > 1 ? itemCount : null,
    );
    if (itemCount <= 1) return frontCard;

    // Stack cards behind the front card to make the selected batch look folded
    // together while it is being dragged.
    return SizedBox(
      width: 230,
      height: 68,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 10,
            top: 10,
            child: Opacity(opacity: 0.45, child: _buildDragCard(l10n, file)),
          ),
          Positioned(
            left: 5,
            top: 5,
            child: Opacity(opacity: 0.7, child: _buildDragCard(l10n, file)),
          ),
          frontCard,
        ],
      ),
    );
  }

  Widget _buildDragCard(
    AppLocalizations l10n,
    RemoteFile file, {
    int? itemCount,
  }) {
    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(8),
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: SizedBox(
        width: 220,
        height: 48,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Icon(
                file.isDirectory ? Icons.folder : _getFileIcon(file.name),
                color: file.isDirectory
                    ? Theme.of(context).colorScheme.primary
                    : null,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  file.name,
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              if (itemCount != null) ...[
                const SizedBox(width: 4),
                Text(
                  l10n.draggingItemsSuffix(itemCount),
                  maxLines: 1,
                  softWrap: false,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _moveItemsToFolder(
    AppLocalizations l10n,
    RemoteFile source,
    String destinationPath,
  ) => _moveRemoteFilesToFolder(l10n, _itemsForMove(source), destinationPath);

  Future<void> _moveRemoteFilesToFolder(
    AppLocalizations l10n,
    List<RemoteFile> items,
    String destinationPath,
  ) async {
    if (items.isEmpty) return;
    final source = items.first;
    final sourcePaths = items.map(_remotePathForFile).toList();
    final sourceParent = ref.read(fileListProvider).currentPath;
    final sourceServerId = ref.read(activeFilesServerProvider)?.id;
    final directoryPaths = items
        .where((item) => item.isDirectory)
        .map(_remotePathForFile)
        .toSet();

    // Do not move a folder into itself or one of its descendants.
    if (items.any((item) {
      final sourcePath = _remotePathForFile(item);
      return item.isDirectory &&
          (destinationPath == sourcePath ||
              destinationPath.startsWith('$sourcePath/'));
    })) {
      return;
    }

    final success = await ref
        .read(fileListProvider.notifier)
        .moveFiles(
          sourcePaths,
          destinationPath,
          directoryPaths: directoryPaths,
        );
    if (mounted) {
      var movedCount = 0;
      final list = ref.read(fileListProvider);
      if (ref.read(activeFilesServerProvider)?.id == sourceServerId &&
          list.currentPath == sourceParent) {
        final remaining = list.files
            .map(
              (item) => sourceParent.isEmpty
                  ? item.name
                  : '$sourceParent/${item.name}',
            )
            .toSet();
        final moved = sourcePaths
            .where((path) => !remaining.contains(path))
            .toList();
        movedCount = moved.length;
        if (moved.isNotEmpty) _removeSelectedKeys(moved);
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            success && items.length > 1
                ? l10n.movedItems(items.length)
                : success
                ? l10n.moved(source.name)
                : movedCount > 0 && items.length > 1
                ? l10n.movedItemsPartialFailure(
                    movedCount,
                    items.length - movedCount,
                  )
                : l10n.failedToMoveFile,
          ),
          backgroundColor: success ? Colors.green : Colors.red,
        ),
      );
    }
  }

  Future<void> _moveDraggedFileToFolder(
    AppLocalizations l10n,
    RemoteFile source,
    RemoteFile destination,
  ) async {
    final currentPath = ref.read(fileListProvider).currentPath;
    final destinationPath = currentPath.isEmpty
        ? destination.name
        : '$currentPath/${destination.name}';
    await _moveItemsToFolder(l10n, source, destinationPath);
  }

  List<PopupMenuEntry<String>> _buildFileMenuItems(
    AppLocalizations l10n,
    RemoteFile file,
  ) {
    final activeServerId = ref.read(activeFilesServerProvider)?.id;
    final hasOtherServer = ref
        .read(enabledServersProvider)
        .any((server) => server.id != activeServerId);
    final items = _itemsForMenuAction(file);
    final canShareFiles = items.every((item) => !item.isDirectory);

    return [
      if (Theme.of(context).platform == TargetPlatform.android && canShareFiles)
        PopupMenuItem(
          value: 'share',
          child: Row(
            children: [
              const Icon(Icons.share_outlined),
              const SizedBox(width: 8),
              Text(l10n.shareFiles),
            ],
          ),
        ),
      PopupMenuItem(
        value: 'download',
        child: Row(
          children: [
            const Icon(Icons.download),
            const SizedBox(width: 8),
            Text(
              items.length > 1
                  ? l10n.downloadSelectedItems
                  : items.first.isDirectory
                  ? l10n.downloadFolder
                  : l10n.download,
            ),
          ],
        ),
      ),
      if (hasOtherServer)
        PopupMenuItem(
          value: 'uploadToServer',
          child: Row(
            children: [
              const Icon(Icons.cloud_upload),
              const SizedBox(width: 8),
              Text(l10n.uploadToServer),
            ],
          ),
        ),
      PopupMenuItem(
        value: 'rename',
        child: Row(
          children: [
            const Icon(Icons.drive_file_rename_outline),
            const SizedBox(width: 8),
            Text(l10n.rename),
          ],
        ),
      ),
      PopupMenuItem(
        value: 'move',
        child: Row(
          children: [
            const Icon(Icons.drive_file_move),
            const SizedBox(width: 8),
            Text(l10n.moveToFolder),
          ],
        ),
      ),
      PopupMenuItem(
        value: 'delete',
        child: Row(
          children: [
            const Icon(Icons.delete, color: Colors.red),
            const SizedBox(width: 8),
            Text(l10n.delete, style: const TextStyle(color: Colors.red)),
          ],
        ),
      ),
    ];
  }

  void _showContextMenu(
    AppLocalizations l10n,
    Offset position,
    RemoteFile file,
  ) {
    showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        position.dx,
        position.dy,
      ),
      items: _buildFileMenuItems(l10n, file),
    ).then((value) {
      if (value != null) {
        _handleFileAction(l10n, value, file);
      }
    });
  }

  String _buildSubtitle(
    AppLocalizations l10n,
    RemoteFile file,
    DownloadCacheState downloadCache,
  ) {
    final parts = <String>[];
    if (file.isDirectory) {
      parts.add(l10n.folder);
    } else if (file.size != null) {
      parts.add(file.displaySize);
    }
    if (file.modifiedTime != null) {
      parts.add(_formatDateTime(l10n, file.modifiedTime!));
    }

    final serverId = ref.read(activeFilesServerProvider)?.id;
    if (serverId != null &&
        downloadCache.isDownloaded(serverId: serverId, file: file)) {
      parts.add(l10n.downloadedStatus);
    }
    return parts.join(' • ');
  }

  String _formatDateTime(AppLocalizations l10n, DateTime dt) {
    final localTime = dt.toLocal();
    final dayDifference = localCalendarDayDifference(DateTime.now(), localTime);
    final time =
        '${localTime.hour.toString().padLeft(2, '0')}:${localTime.minute.toString().padLeft(2, '0')}';

    if (dayDifference == 0) {
      return l10n.todayTime(time);
    } else if (dayDifference == 1) {
      return l10n.yesterdayTime(time);
    } else if (dayDifference > 1 && dayDifference < 7) {
      return l10n.daysAgo(dayDifference);
    } else {
      return '${localTime.year}-${localTime.month.toString().padLeft(2, '0')}-${localTime.day.toString().padLeft(2, '0')}';
    }
  }

  IconData _getFileIcon(String fileName) {
    final ext = p.extension(fileName).toLowerCase();
    switch (ext) {
      case '.pdf':
        return Icons.picture_as_pdf;
      case '.doc':
      case '.docx':
        return Icons.description;
      case '.xls':
      case '.xlsx':
        return Icons.table_chart;
      case '.ppt':
      case '.pptx':
        return Icons.slideshow;
      case '.jpg':
      case '.jpeg':
      case '.png':
      case '.gif':
      case '.webp':
      case '.bmp':
        return Icons.image;
      case '.mp4':
      case '.avi':
      case '.mov':
      case '.mkv':
        return Icons.video_file;
      case '.mp3':
      case '.wav':
      case '.flac':
      case '.aac':
        return Icons.audio_file;
      case '.zip':
      case '.rar':
      case '.7z':
      case '.tar':
      case '.gz':
        return Icons.folder_zip;
      case '.txt':
      case '.md':
        return Icons.text_snippet;
      case '.json':
      case '.xml':
      case '.yaml':
      case '.yml':
        return Icons.data_object;
      case '.dart':
      case '.js':
      case '.ts':
      case '.py':
      case '.java':
      case '.c':
      case '.cpp':
      case '.h':
        return Icons.code;
      default:
        return Icons.insert_drive_file;
    }
  }

  void _handleFileAction(
    AppLocalizations l10n,
    String action,
    RemoteFile file,
  ) {
    final items = _itemsForMenuAction(file);
    switch (action) {
      case 'download':
        _downloadItems(l10n, items);
        break;
      case 'share':
        _shareFiles(l10n, items);
        break;
      case 'uploadToServer':
        _prepareItemsForPendingUpload(l10n, items);
        break;
      case 'rename':
        _renameFile(l10n, file);
        break;
      case 'move':
        _moveToFolder(l10n, items);
        break;
      case 'delete':
        _confirmDelete(l10n, items);
        break;
    }
  }

  Future<void> _downloadItems(
    AppLocalizations l10n,
    List<RemoteFile> items,
  ) async {
    final server = ref.read(activeFilesServerProvider);
    if (server == null || items.isEmpty) return;
    final currentPath = ref.read(fileListProvider).currentPath;
    final configuredDirectory =
        ref.read(configProvider).valueOrNull?.downloadLocation ?? '';
    for (final item in items) {
      if (!mounted || ref.read(activeFilesServerProvider)?.id != server.id) {
        return;
      }
      final remoteName = currentPath.isEmpty
          ? item.name
          : '$currentPath/${item.name}';
      if (item.isDirectory) {
        // Folder downloads use a separate transfer state and cannot start
        // while any queued file download is still running.
        while (mounted && ref.read(downloadStateProvider).isDownloading) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        if (!mounted || ref.read(activeFilesServerProvider)?.id != server.id) {
          return;
        }
        await _downloadFolder(
          l10n,
          item,
          sourceServer: server,
          configuredDirectory: configuredDirectory,
          sourceRemoteName: remoteName,
        );
      } else {
        await _downloadFile(
          l10n,
          item,
          sourceServer: server,
          configuredDirectory: configuredDirectory,
          sourceRemoteName: remoteName,
        );
      }
    }
  }

  Future<void> _shareFiles(
    AppLocalizations l10n,
    List<RemoteFile> remoteFiles,
  ) async {
    if (remoteFiles.isEmpty || remoteFiles.any((file) => file.isDirectory)) {
      return;
    }
    final server = ref.read(activeFilesServerProvider);
    if (server == null) return;

    final configuredDirectory =
        ref.read(configProvider).valueOrNull?.downloadLocation ?? '';
    final currentPath = ref.read(fileListProvider).currentPath;
    try {
      final prepared = await prepareShareFilePaths(
        remoteFiles,
        (file) => _ensureLocalCopy(
          l10n,
          file,
          server: server,
          configuredDirectory: configuredDirectory,
          currentPath: currentPath,
          showDownloadNotification: false,
        ),
      );
      if (!mounted) return;
      if (prepared.failedFile case final failed?) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.shareFilesPrepareFailed(failed.name)),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }
      await SharePlus.instance.share(
        ShareParams(
          files: prepared.paths.map((path) => XFile(path)).toList(),
          title: l10n.shareFiles,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.error(error.toString())),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _prepareItemsForPendingUpload(
    AppLocalizations l10n,
    List<RemoteFile> items,
  ) async {
    final sourceServer = ref.read(activeFilesServerProvider);
    if (sourceServer == null) return;
    final root = ref.read(configProvider).valueOrNull?.downloadLocation ?? '';
    final currentPath = ref.read(fileListProvider).currentPath;
    final paths = <String>[];
    for (final item in items) {
      final localPath = await _ensureLocalCopy(
        l10n,
        item,
        server: sourceServer,
        configuredDirectory: root,
        currentPath: currentPath,
        showDownloadNotification: false,
      );
      if (!mounted) return;
      if (localPath == null) {
        _showBatchPreparationFailure(l10n, item);
        return;
      }
      paths.add(localPath);
    }
    if (paths.isNotEmpty) {
      ref.read(pendingUploadProvider.notifier).addFiles(paths);
    }
  }

  Future<void> _uploadDroppedItemsToServer(
    ServerConfig target,
    RemoteFile source,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final sourceServer = ref.read(activeFilesServerProvider);
    if (sourceServer == null) return;
    final root = ref.read(configProvider).valueOrNull?.downloadLocation ?? '';
    final currentPath = ref.read(fileListProvider).currentPath;
    final paths = <String>[];
    for (final item in _itemsForMove(source)) {
      final localPath = await _ensureLocalCopy(
        l10n,
        item,
        server: sourceServer,
        configuredDirectory: root,
        currentPath: currentPath,
        showDownloadNotification: false,
      );
      if (!mounted) return;
      if (localPath == null) {
        _showBatchPreparationFailure(l10n, item);
        return;
      }
      paths.add(localPath);
    }
    if (paths.isEmpty) return;

    // Reuse the normal upload queue so the target upload has the same
    // progress display, retry behavior, and completion handling.
    await _switchFilesServer(target);
    await _enqueueLocalPathsForUpload(paths);
  }

  void _showBatchPreparationFailure(AppLocalizations l10n, RemoteFile file) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.batchUploadPrepareFailed(file.name)),
        backgroundColor: Colors.red,
      ),
    );
  }

  Future<void> _enqueueLocalPathsForUpload(List<String> paths) async {
    final files = <String>[];
    final folders = <String>[];
    for (final path in paths) {
      final entityType = await FileSystemEntity.type(path);
      if (entityType == FileSystemEntityType.directory) {
        folders.add(path);
      } else if (entityType == FileSystemEntityType.file) {
        files.add(path);
      }
    }

    for (final folder in folders) {
      await ref.read(uploadQueueProvider.notifier).addFolder(folder);
    }
    if (files.isNotEmpty) {
      await ref.read(uploadQueueProvider.notifier).addFiles(files);
    }
  }

  Future<String?> _ensureLocalCopy(
    AppLocalizations l10n,
    RemoteFile file, {
    required ServerConfig server,
    required String configuredDirectory,
    required String currentPath,
    bool showDownloadNotification = true,
  }) async {
    await ref.read(downloadCacheProvider.notifier).ready;
    if (!mounted) return null;
    final cache = ref.read(downloadCacheProvider);
    final cachedPath = cache.localPathFor(serverId: server.id, file: file);
    if (cachedPath != null) return cachedPath;
    final remoteName = currentPath.isEmpty
        ? file.name
        : '$currentPath/${file.name}';

    if (file.isDirectory) {
      await _downloadFolder(
        l10n,
        file,
        sourceServer: server,
        configuredDirectory: configuredDirectory,
        sourceRemoteName: remoteName,
      );
    } else {
      await _downloadFile(
        l10n,
        file,
        sourceServer: server,
        configuredDirectory: configuredDirectory,
        sourceRemoteName: remoteName,
        showNotification: showDownloadNotification,
      );
    }
    if (!mounted) return null;
    return ref
        .read(downloadCacheProvider)
        .localPathFor(serverId: server.id, file: file);
  }

  Future<void> _moveToFolder(
    AppLocalizations l10n,
    List<RemoteFile> items,
  ) async {
    final fileListState = ref.read(fileListProvider);
    final excludedPaths = items
        .where((item) => item.isDirectory)
        .map(_remotePathForFile)
        .toList();
    final destinationPath = await showDialog<String>(
      context: context,
      builder: (context) => _FolderPickerDialog(
        l10n: l10n,
        service: ref.read(webDavFilesServiceProvider),
        currentParentPath: fileListState.currentPath,
        excludedPaths: excludedPaths,
      ),
    );

    if (destinationPath == null ||
        destinationPath == fileListState.currentPath) {
      return;
    }

    await _moveRemoteFilesToFolder(l10n, items, destinationPath);
  }

  Future<void> _createFolder(AppLocalizations l10n) async {
    final controller = TextEditingController();
    try {
      final folderName = await showDialog<String>(
        context: context,
        builder: (dialogContext) {
          String? validationError;

          return StatefulBuilder(
            builder: (context, setState) {
              void submit() {
                final value = controller.text.trim();
                if (value.isEmpty) {
                  setState(() => validationError = l10n.folderNameRequired);
                  return;
                }
                if (value == '.' ||
                    value == '..' ||
                    value.contains('/') ||
                    value.contains('\\')) {
                  setState(() => validationError = l10n.folderNameInvalid);
                  return;
                }
                Navigator.of(dialogContext).pop(value);
              }

              return AlertDialog(
                title: Text(l10n.createFolder),
                content: TextField(
                  controller: controller,
                  autofocus: true,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => submit(),
                  decoration: InputDecoration(
                    hintText: l10n.folderNameHint,
                    errorText: validationError,
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: Text(l10n.cancel),
                  ),
                  FilledButton(
                    onPressed: submit,
                    child: Text(l10n.createFolder),
                  ),
                ],
              );
            },
          );
        },
      );

      if (folderName == null) return;

      final success = await ref
          .read(fileListProvider.notifier)
          .createFolder(folderName);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              success
                  ? l10n.folderCreated(folderName)
                  : l10n.failedToCreateFolder,
            ),
            backgroundColor: success ? Colors.green : Colors.red,
          ),
        );
      }
    } finally {
      controller.dispose();
    }
  }

  Future<void> _pasteClipboardFiles() async {
    final l10n = AppLocalizations.of(context)!;
    final remoteBasePath = _currentUploadBasePath;
    try {
      final clipboard = SystemClipboard.instance;
      if (clipboard == null) throw UnsupportedError(l10n.clipboardUnavailable);
      final reader = await clipboard.read();
      final paths = <String>[];
      final temp = await getTemporaryDirectory();
      final clipboardDirectory = Directory(
        p.join(temp.path, 'RemoteSendClipboard'),
      );
      var imageIndex = 0;

      for (final item in reader.items) {
        final uri = item.canProvide(Formats.fileUri)
            ? await item.readValue(Formats.fileUri)
            : null;
        if (uri != null && uri.isScheme('file')) {
          final filePath = uri.toFilePath(windows: Platform.isWindows);
          if (await File(filePath).exists() && !paths.contains(filePath)) {
            paths.add(filePath);
          }
          continue;
        }

        if (item.canProvide(Formats.png)) {
          final bytes = await _readClipboardFile(item, Formats.png);
          if (bytes != null && bytes.isNotEmpty) {
            await clipboardDirectory.create(recursive: true);
            final image = File(
              p.join(
                clipboardDirectory.path,
                'clipboard_${DateTime.now().millisecondsSinceEpoch}_${imageIndex++}.png',
              ),
            );
            await image.writeAsBytes(bytes, flush: true);
            paths.add(image.path);
          }
        }
      }

      if (paths.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.clipboardNoFilesOrImages)),
          );
        }
        return;
      }

      await ref
          .read(uploadQueueProvider.notifier)
          .addFiles(paths, remoteBasePath: remoteBasePath);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.addedFilesToQueue(paths.length))),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.error(error.toString())),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<Uint8List?> _readClipboardFile(DataReader reader, FileFormat format) {
    final completer = Completer<Uint8List?>();
    final progress = reader.getFile(format, (file) async {
      try {
        completer.complete(await file.readAll());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    }, onError: (error) => completer.completeError(error));
    if (progress == null) return Future.value(null);
    return completer.future;
  }

  Future<void> _pickAndUploadFiles() async {
    final l10n = AppLocalizations.of(context)!;
    final remoteBasePath = _currentUploadBasePath;
    try {
      final result = await FilePicker.platform.pickFiles(allowMultiple: true);
      if (result == null || result.files.isEmpty) return;

      final files = result.files.where((f) => f.path != null).toList();
      if (files.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.couldNotAccessFiles),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }

      // Add files to the upload queue
      final filePaths = files.map((f) => f.path!).toList();
      await ref
          .read(uploadQueueProvider.notifier)
          .addFiles(filePaths, remoteBasePath: remoteBasePath);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.addedFilesToQueue(files.length)),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.error(e.toString())),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _pickAndUploadFolder() async {
    final l10n = AppLocalizations.of(context)!;
    final remoteParentPath = _currentUploadBasePath;
    try {
      final folderPath = await FilePicker.platform.getDirectoryPath(
        dialogTitle: l10n.selectFolderToUpload,
      );
      if (folderPath == null) return;

      final folderName = p.basename(folderPath);

      // Add folder to the upload queue
      await ref
          .read(uploadQueueProvider.notifier)
          .addFolder(folderPath, remoteParentPath: remoteParentPath);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.addedFolderToQueue(folderName)),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.error(e.toString())),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _showAlreadyDownloaded(
    AppLocalizations l10n,
    RemoteFile file,
    String localPath, {
    VoidCallback? redownload,
  }) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.alreadyDownloaded(file.name)),
        action: SnackBarAction(
          label: redownload == null ? l10n.openFolder : l10n.downloadAgain,
          onPressed:
              redownload ??
              () => _openDownloadLocation(
                directory: file.isDirectory ? localPath : p.dirname(localPath),
              ),
        ),
      ),
    );
  }

  Future<void> _installDownloadedApk(
    AppLocalizations l10n,
    String localPath,
  ) async {
    final result = await ref
        .read(androidApkInstallerServiceProvider)
        .install(localPath);
    if (!mounted || result == AndroidApkInstallResult.started) return;
    final message = switch (result) {
      AndroidApkInstallResult.permissionDenied =>
        l10n.apkInstallPermissionDenied,
      AndroidApkInstallResult.unavailable => l10n.apkInstallerUnavailable,
      AndroidApkInstallResult.failed ||
      AndroidApkInstallResult.untrusted => l10n.apkInstallFailed,
      AndroidApkInstallResult.started => null,
    };
    if (message != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  void _openFile(AppLocalizations l10n, RemoteFile file) {
    final kind = previewKindForFileName(file.name);
    if (kind == null) {
      _downloadFile(l10n, file, installApkAfterDownload: true);
      return;
    }
    final server = ref.read(activeFilesServerProvider);
    if (server == null) return;
    final currentPath = ref.read(fileListProvider).currentPath;
    final remoteName = currentPath.isEmpty
        ? file.name
        : '$currentPath/${file.name}';
    final service = ref.read(downloadSourceServiceProvider)(server);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FilePreviewScreen(
          file: file,
          remoteName: remoteName,
          kind: kind,
          service: service,
          onDownload: () => _downloadFile(
            l10n,
            file,
            sourceServer: server,
            sourceRemoteName: remoteName,
          ),
        ),
      ),
    );
  }

  Future<void> _downloadFile(
    AppLocalizations l10n,
    RemoteFile file, {
    ServerConfig? sourceServer,
    String? configuredDirectory,
    String? sourceRemoteName,
    bool installApkAfterDownload = false,
    bool showNotification = true,
  }) async {
    try {
      final shouldInstallApk =
          installApkAfterDownload &&
          !file.isDirectory &&
          p.extension(file.name).toLowerCase() == '.apk' &&
          ref.read(androidApkInstallerSupportedProvider);
      final fileListState = ref.read(fileListProvider);
      final remoteName =
          sourceRemoteName ??
          (fileListState.currentPath.isEmpty
              ? file.name
              : '${fileListState.currentPath}/${file.name}');
      final server = sourceServer ?? ref.read(activeFilesServerProvider);
      if (server == null) return;
      final root =
          configuredDirectory ??
          ref.read(configProvider).valueOrNull?.downloadLocation ??
          '';
      final paths = ref.read(downloadPathServiceProvider);
      final service = ref.read(downloadSourceServiceProvider)(server);

      await ref.read(downloadCacheProvider.notifier).ready;
      if (!mounted) return;
      final cachedPath = ref
          .read(downloadCacheProvider)
          .localPathFor(serverId: server.id, file: file);
      if (cachedPath != null) {
        if (shouldInstallApk) {
          await _installDownloadedApk(l10n, cachedPath);
        } else {
          _showAlreadyDownloaded(l10n, file, cachedPath);
        }
        return;
      }
      final downloadPath = await paths.downloadPath(
        configuredDirectory: root,
        server: server,
        fileName: file.name,
      );
      if (!mounted) return;

      final cache = ref.read(downloadCacheProvider.notifier);
      // Completion metadata must also run when retried from the transfer page.
      final success = await ref
          .read(downloadStateProvider.notifier)
          .downloadFile(
            remoteName: remoteName,
            localPath: downloadPath,
            fileSize: file.size,
            serviceOverride: service,
            onCompleted: () => cache.markDownloaded(
              serverId: server.id,
              file: file,
              localPath: downloadPath,
            ),
          );
      if (!mounted) return;

      if (mounted && showNotification) {
        // Skip if state was cleared by user during download
        final dlState = ref.read(downloadStateProvider);
        if (dlState.items.isEmpty && !dlState.isDownloading) return;

        if (success && shouldInstallApk) {
          await _installDownloadedApk(l10n, downloadPath);
          return;
        }

        if (success) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  Expanded(
                    child: Text(l10n.downloaded(p.basename(downloadPath))),
                  ),
                  GestureDetector(
                    onTap: () => _openDownloadLocation(
                      directory: p.dirname(downloadPath),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 12),
                      child: Text(
                        l10n.openFolder,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              backgroundColor: Colors.green,
              duration: const Duration(seconds: 3),
              showCloseIcon: true,
            ),
          );
        } else {
          final dlState = ref.read(downloadStateProvider);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(dlState.error ?? l10n.downloadFailed),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted && showNotification) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.error(e.toString())),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _downloadFolder(
    AppLocalizations l10n,
    RemoteFile folder, {
    bool force = false,
    ServerConfig? sourceServer,
    String? configuredDirectory,
    String? sourceRemoteName,
  }) async {
    final dlState = ref.read(downloadStateProvider);
    if (dlState.isDownloading) return;

    final fileListState = ref.read(fileListProvider);
    final server = sourceServer ?? ref.read(activeFilesServerProvider);
    if (server == null) return;
    final root =
        configuredDirectory ??
        ref.read(configProvider).valueOrNull?.downloadLocation ??
        '';
    final remoteFolderName =
        sourceRemoteName ??
        (fileListState.currentPath.isEmpty
            ? folder.name
            : '${fileListState.currentPath}/${folder.name}');
    final paths = ref.read(downloadPathServiceProvider);
    final service = ref.read(downloadSourceServiceProvider)(server);

    try {
      await ref.read(downloadCacheProvider.notifier).ready;
      if (!mounted) return;
      final cachedPath = ref
          .read(downloadCacheProvider)
          .localPathFor(serverId: server.id, file: folder);
      if (cachedPath != null && !force) {
        _showAlreadyDownloaded(
          l10n,
          folder,
          cachedPath,
          redownload: () => _downloadFolder(
            l10n,
            folder,
            force: true,
            sourceServer: server,
            configuredDirectory: root,
            sourceRemoteName: remoteFolderName,
          ),
        );
        return;
      }
      // A forced refresh must not leave an old green cache record if it fails.
      await ref
          .read(downloadCacheProvider.notifier)
          .invalidate(serverId: server.id, file: folder);
      if (!mounted) return;
      final localFolderPath = await paths.downloadPath(
        configuredDirectory: root,
        server: server,
        fileName: folder.name,
        isDirectory: true,
      );
      if (!mounted) return;

      final cache = ref.read(downloadCacheProvider.notifier);
      // Retried children complete the original directory's metadata transaction.
      final downloadResult = await ref
          .read(downloadStateProvider.notifier)
          .downloadFolder(
            remoteFolderName: remoteFolderName,
            localFolderPath: localFolderPath,
            serviceOverride: service,
            onCompleted: () => cache.markDownloaded(
              serverId: server.id,
              file: folder,
              localPath: localFolderPath,
            ),
          );
      if (!mounted) return;

      if (mounted) {
        if (downloadResult.isSuccess) {
          final count = downloadResult.data ?? 0;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.downloadedFolderWithCount(folder.name, count),
                    ),
                  ),
                  GestureDetector(
                    onTap: () =>
                        _openDownloadLocation(directory: localFolderPath),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 12),
                      child: Text(
                        l10n.openFolder,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              backgroundColor: Colors.green,
              duration: const Duration(seconds: 3),
              showCloseIcon: true,
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                downloadResult.error?.userMessage ?? l10n.downloadFailed,
              ),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.error(e.toString())),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _renameFile(AppLocalizations l10n, RemoteFile file) async {
    var editedName = file.name;
    final newName = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        String? validationError;
        return StatefulBuilder(
          builder: (context, setState) {
            void submit() {
              final value = editedName.trim();
              if (value.isEmpty) {
                setState(() => validationError = l10n.renameFileNameRequired);
                return;
              }
              if (value == '.' ||
                  value == '..' ||
                  value.contains('/') ||
                  value.contains('\\')) {
                setState(() => validationError = l10n.renameFileNameInvalid);
                return;
              }
              Navigator.of(
                dialogContext,
              ).pop(value == file.name ? null : value);
            }

            return AlertDialog(
              title: Text(l10n.renameFile),
              content: TextFormField(
                initialValue: file.name,
                onChanged: (value) => editedName = value,
                autofocus: true,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => submit(),
                decoration: InputDecoration(
                  hintText: l10n.renameFileHint,
                  errorText: validationError,
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: Text(l10n.cancel),
                ),
                FilledButton(onPressed: submit, child: Text(l10n.rename)),
              ],
            );
          },
        );
      },
    );
    if (newName == null || !mounted) return;

    final fileListState = ref.read(fileListProvider);
    final remotePath = fileListState.currentPath.isEmpty
        ? file.name
        : '${fileListState.currentPath}/${file.name}';
    final success = await ref
        .read(fileListProvider.notifier)
        .renameFile(remotePath, newName, isDirectory: file.isDirectory);
    if (mounted) {
      if (success) _removeSelectedKeys([remotePath]);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            success ? l10n.renamed(newName) : l10n.failedToRenameFile,
          ),
          backgroundColor: success ? Colors.green : Colors.red,
        ),
      );
    }
  }

  Future<void> _confirmDelete(
    AppLocalizations l10n,
    List<RemoteFile> items,
  ) async {
    if (items.isEmpty) return;
    final paths = items.map(_remotePathForFile).toList();
    final serverId = ref.read(activeFilesServerProvider)?.id;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(items.length == 1 ? l10n.deleteFile : l10n.deleteItems),
        content: Text(
          items.length == 1
              ? l10n.deleteFileConfirm(items.first.name)
              : l10n.deleteItemsConfirm(items.length),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true ||
        !mounted ||
        ref.read(activeFilesServerProvider)?.id != serverId) {
      return;
    }

    final deletedPaths = <String>[];
    final notifier = ref.read(fileListProvider.notifier);
    for (final path in paths) {
      if (!mounted || ref.read(activeFilesServerProvider)?.id != serverId) {
        break;
      }
      if (await notifier.deleteFile(path)) deletedPaths.add(path);
    }
    if (!mounted || ref.read(activeFilesServerProvider)?.id != serverId) return;
    if (deletedPaths.isNotEmpty) _removeSelectedKeys(deletedPaths);
    final failures = paths.length - deletedPaths.length;
    final message = failures > 0
        ? items.length == 1
              ? l10n.failedToDeleteFile
              : l10n.deleteItemsPartialFailure(deletedPaths.length, failures)
        : items.length == 1
        ? l10n.deleted(items.first.name)
        : l10n.deletedItems(deletedPaths.length);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: failures == 0 ? Colors.green : Colors.red,
      ),
    );
  }
}

class _FolderPickerDialog extends StatefulWidget {
  final AppLocalizations l10n;
  final WebDavService service;
  final String currentParentPath;
  final List<String> excludedPaths;

  const _FolderPickerDialog({
    required this.l10n,
    required this.service,
    required this.currentParentPath,
    this.excludedPaths = const [],
  });

  @override
  State<_FolderPickerDialog> createState() => _FolderPickerDialogState();
}

class _FolderPickerDialogState extends State<_FolderPickerDialog> {
  String _currentPath = '';
  List<RemoteFile> _folders = const [];
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadFolders();
  }

  Future<void> _loadFolders() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final result = await widget.service.listFiles(
      _currentPath.isEmpty ? null : _currentPath,
    );
    if (!mounted) return;

    if (result.isSuccess) {
      final folders = (result.data ?? [])
          .where((file) => file.isDirectory)
          .where((folder) => !_isExcluded(_folderPath(folder.name)))
          .toList();
      setState(() {
        _folders = folders;
        _isLoading = false;
      });
    } else {
      setState(() {
        _isLoading = false;
        _error = result.error?.userMessage;
      });
    }
  }

  String _folderPath(String folderName) {
    return _currentPath.isEmpty ? folderName : '$_currentPath/$folderName';
  }

  bool _isExcluded(String path) {
    return widget.excludedPaths.any(
      (excludedPath) =>
          path == excludedPath || path.startsWith('$excludedPath/'),
    );
  }

  Future<void> _enterFolder(String folderName) async {
    setState(() => _currentPath = _folderPath(folderName));
    await _loadFolders();
  }

  Future<void> _navigateUp() async {
    final parts = _currentPath.split('/');
    parts.removeLast();
    setState(() => _currentPath = parts.join('/'));
    await _loadFolders();
  }

  Widget _buildFolderContent() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            TextButton(onPressed: _loadFolders, child: Text(widget.l10n.retry)),
          ],
        ),
      );
    }
    if (_folders.isEmpty) {
      return Center(child: Text(widget.l10n.noSubfolders));
    }

    return ListView.builder(
      itemCount: _folders.length,
      itemBuilder: (context, index) {
        final folder = _folders[index];
        final folderPath = _folderPath(folder.name);
        return ListTile(
          leading: const Icon(Icons.folder),
          title: Text(folder.name),
          trailing: IconButton(
            tooltip: widget.l10n.moveHere,
            icon: const Icon(Icons.check),
            onPressed: () => Navigator.of(context).pop(folderPath),
          ),
          onTap: () => _enterFolder(folder.name),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final canMoveHere = _currentPath != widget.currentParentPath;
    return AlertDialog(
      title: Text(widget.l10n.moveToFolder),
      content: SizedBox(
        width: 420,
        height: 360,
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: widget.l10n.goBack,
                  onPressed: _currentPath.isEmpty ? null : _navigateUp,
                  icon: const Icon(Icons.arrow_back),
                ),
                Expanded(
                  child: Text(
                    _currentPath.isEmpty ? widget.l10n.filesRoot : _currentPath,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const Divider(height: 1),
            Expanded(child: _buildFolderContent()),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.l10n.cancel),
        ),
        FilledButton(
          onPressed: canMoveHere
              ? () => Navigator.of(context).pop(_currentPath)
              : null,
          child: Text(widget.l10n.moveHere),
        ),
      ],
    );
  }
}
