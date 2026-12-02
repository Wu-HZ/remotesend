import 'dart:io';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:cross_file/cross_file.dart';
import 'package:window_manager/window_manager.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:share_handler/share_handler.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';
import 'utils/external_drop_upload_path.dart';
import 'utils/native_drop_file_reader.dart';
import 'l10n/app_localizations.dart';
import 'providers/app_visibility_provider.dart';
import 'providers/clipboard_sync_provider.dart';
import 'providers/download_state_provider.dart';
import 'providers/config_provider.dart';
import 'providers/gotify_coordinator_provider.dart';
import 'providers/text_send_provider.dart';
import 'providers/webdav_provider.dart';
import 'providers/windows_update_provider.dart';
import 'providers/android_update_provider.dart';
import 'providers/upload_queue_provider.dart';
import 'providers/local_upload_api_provider.dart';
import 'providers/pending_upload_provider.dart';
import 'providers/camera_capture_provider.dart';
import 'providers/opened_file_provider.dart';
import 'screens/home_screen.dart';
import 'services/window_service.dart';
import 'services/clipboard_sync_background.dart';
import 'services/windows_update_manifest.dart';
import 'services/android_update_manifest.dart';
import 'widgets/windows_update_prompt.dart';
import 'widgets/android_update_prompt.dart';

@pragma('vm:entry-point')
void clipboardSyncBackgroundMain() {
  unawaited(startClipboardSyncBackground());
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize window manager for desktop platforms
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    await windowManager.ensureInitialized();

    const double defaultWidth = 420;
    const double defaultHeight = 630;
    final windowService = WindowService();
    final savedState = await windowService.load();

    final windowOptions = const WindowOptions(
      size: Size(defaultWidth, defaultHeight),
      minimumSize: Size(320, 480),
      center: true,
      skipTaskbar: false,
      titleBarStyle: TitleBarStyle.normal,
    );

    final windowCloseHandler = _WindowCloseHandler(windowService);
    windowManager.addListener(windowCloseHandler);

    await windowManager.waitUntilReadyToShow(windowOptions, () async {
      if (savedState != null && savedState.rect != null) {
        await windowManager.setBounds(savedState.rect!);
        if (savedState.isMaximized) {
          await windowManager.maximize();
        }
      }

      await windowManager.show();
      await windowManager.focus();

      windowCloseHandler.saveCurrentState();
    });
  }

  runApp(const ProviderScope(child: RemoteSendApp()));
}

class RemoteSendApp extends ConsumerStatefulWidget {
  const RemoteSendApp({super.key});

  @override
  ConsumerState<RemoteSendApp> createState() => _RemoteSendAppState();
}

class _RemoteSendAppState extends ConsumerState<RemoteSendApp>
    with WidgetsBindingObserver, WindowListener {
  bool _autoConnectAttempted = false;
  bool _isDragging = false;
  final List<SharedMedia> _pendingSharedMedia = [];
  Timer? _automaticUpdateTimer;
  Timer? _updatePromptTimer;
  final _rootNavigatorKey = GlobalKey<NavigatorState>();
  String? _promptedPackage;
  bool _updatePromptOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_isDesktop) {
      windowManager.addListener(this);
      Future.microtask(() async {
        final isFocused = await windowManager.isFocused();
        if (mounted) _setAppForeground(isFocused);
      });
    }
    _initShareHandler();
    // Initialize config on app start
    Future.microtask(() {
      final configLoaded = ref.read(configProvider.notifier).initialize();
      ref.read(cameraCaptureProvider.notifier).initialize();
      ref.read(openedFileProvider.notifier).initialize();
      if (Platform.isWindows || Platform.isAndroid) {
        unawaited(
          configLoaded.then((_) async {
            if (!mounted) return;
            if (Platform.isWindows) {
              await ref.read(windowsUpdateProvider.notifier).check();
            } else {
              await ref.read(androidUpdateProvider.notifier).check();
            }
          }),
        );
        _updatePromptTimer = Timer.periodic(const Duration(seconds: 3), (_) {
          if (Platform.isWindows) {
            _maybeOfferWindowsUpdate();
          } else {
            _maybeOfferAndroidUpdate();
          }
        });
        _automaticUpdateTimer = Timer.periodic(const Duration(minutes: 15), (
          _,
        ) {
          if (!mounted) return;
          if (Platform.isWindows) {
            unawaited(ref.read(windowsUpdateProvider.notifier).check());
          } else {
            unawaited(ref.read(androidUpdateProvider.notifier).check());
          }
        });
      }
    });
  }

  void _maybeOfferWindowsUpdate() {
    if (!mounted ||
        !Platform.isWindows ||
        _updatePromptOpen ||
        _isDragging ||
        !ref.read(appForegroundProvider)) {
      return;
    }
    final update = ref.read(windowsUpdateProvider);
    final manifest = update.manifest;
    if (update.phase != WindowsUpdatePhase.ready || manifest == null) return;
    final packageId = '${manifest.version}:${manifest.sha256}';
    if (_promptedPackage == packageId) return;
    final navigator = _rootNavigatorKey.currentState;
    if (navigator == null || navigator.canPop()) return;
    final upload = ref.read(uploadQueueProvider);
    final download = ref.read(downloadStateProvider);
    if (upload.isProcessing ||
        upload.pendingCount > 0 ||
        download.isDownloading ||
        download.pendingCount > 0) {
      return;
    }
    _promptedPackage = packageId;
    _updatePromptOpen = true;
    unawaited(_showWindowsUpdatePrompt(manifest, packageId));
  }

  Future<void> _showWindowsUpdatePrompt(
    WindowsUpdateManifest manifest,
    String packageId,
  ) async {
    try {
      final approved = await showDialog<bool>(
        context: _rootNavigatorKey.currentContext!,
        builder: (context) => WindowsUpdatePrompt(manifest: manifest),
      );
      if (!mounted || approved != true || _promptedPackage != packageId) return;
      final update = ref.read(windowsUpdateProvider);
      if (update.phase != WindowsUpdatePhase.ready ||
          update.manifest?.version != manifest.version ||
          update.manifest?.sha256 != manifest.sha256) {
        return;
      }
      final installed = await ref
          .read(windowsUpdateProvider.notifier)
          .install();
      if (mounted &&
          !installed &&
          ref.read(windowsUpdateProvider).phase == WindowsUpdatePhase.ready) {
        _promptedPackage =
            null; // A transfer started while the prompt was open.
      }
    } catch (_) {
      if (mounted && _promptedPackage == packageId) _promptedPackage = null;
    } finally {
      _updatePromptOpen = false;
    }
  }

  void _maybeOfferAndroidUpdate() {
    if (!mounted ||
        !Platform.isAndroid ||
        _updatePromptOpen ||
        _isDragging ||
        !ref.read(appForegroundProvider)) {
      return;
    }
    final update = ref.read(androidUpdateProvider);
    final manifest = update.manifest;
    if (update.phase != AndroidUpdatePhase.ready || manifest == null) return;
    final packageId = 'android:${manifest.version}:${manifest.sha256}';
    if (_promptedPackage == packageId) return;
    final navigator = _rootNavigatorKey.currentState;
    if (navigator == null || navigator.canPop()) return;
    final upload = ref.read(uploadQueueProvider);
    final download = ref.read(downloadStateProvider);
    if (upload.isProcessing ||
        upload.pendingCount > 0 ||
        download.isDownloading ||
        download.pendingCount > 0) {
      return;
    }
    _promptedPackage = packageId;
    _updatePromptOpen = true;
    unawaited(_showAndroidUpdatePrompt(manifest, packageId));
  }

  Future<void> _showAndroidUpdatePrompt(
    AndroidUpdateManifest manifest,
    String packageId,
  ) async {
    try {
      final approved = await showDialog<bool>(
        context: _rootNavigatorKey.currentContext!,
        builder: (context) => AndroidUpdatePrompt(manifest: manifest),
      );
      if (!mounted || approved != true || _promptedPackage != packageId) return;
      final update = ref.read(androidUpdateProvider);
      if (update.phase != AndroidUpdatePhase.ready ||
          update.manifest?.version != manifest.version ||
          update.manifest?.sha256 != manifest.sha256) {
        return;
      }
      // Android always displays its own installer (and potentially per-app
      // unknown-sources settings); never claim a silent or automatic install.
      await ref.read(androidUpdateProvider.notifier).install();
    } catch (_) {
      if (mounted && _promptedPackage == packageId) _promptedPackage = null;
    } finally {
      _updatePromptOpen = false;
    }
  }

  bool get _isDesktop =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  void _setAppForeground(bool isForeground) {
    if (!mounted) return;
    ref.read(appForegroundProvider.notifier).state = isForeground;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_isDesktop) {
      _setAppForeground(state == AppLifecycleState.resumed);
      if (Platform.isAndroid && state == AppLifecycleState.resumed && mounted) {
        // Startup's configLoaded callback performs the first check with the
        // saved source. A premature check here could throttle that request.
        if (ref.read(configProvider).valueOrNull != null) {
          unawaited(ref.read(androidUpdateProvider.notifier).check());
        }
        _maybeOfferAndroidUpdate();
      }
    }
  }

  @override
  void onWindowFocus() {
    _setAppForeground(true);
    if (Platform.isWindows && mounted) {
      unawaited(ref.read(windowsUpdateProvider.notifier).check());
      _maybeOfferWindowsUpdate();
    }
  }

  @override
  void onWindowBlur() => _setAppForeground(false);

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _automaticUpdateTimer?.cancel();
    _updatePromptTimer?.cancel();
    if (_isDesktop) windowManager.removeListener(this);
    super.dispose();
  }

  void _initShareHandler() {
    if (!Platform.isAndroid && !Platform.isIOS) return;

    final handler = ShareHandlerPlatform.instance;

    // Cold start — app launched via share intent
    handler.getInitialSharedMedia().then((media) {
      if (media != null) _processSharedMedia(media);
    });

    // Warm start — share received while app is running
    handler.sharedMediaStream.listen((media) {
      _processSharedMedia(media);
    });
  }

  void _processSharedMedia(SharedMedia media) {
    if (!mounted) return;
    if (ref.read(configProvider).valueOrNull == null) {
      _pendingSharedMedia.add(media);
      return;
    }
    bool hasText = false;
    bool hasFiles = false;

    // Text shares → TextBridge
    if (media.content != null && media.content!.trim().isNotEmpty) {
      ref.read(textSendControllerProvider).send(media.content!);
      hasText = true;
    }

    // File shares → Upload queue
    final attachmentsList = <String>[];
    for (final a in media.attachments ?? <SharedAttachment?>[]) {
      if (a?.path case final p?) {
        attachmentsList.add(p);
      }
    }

    if (attachmentsList.isNotEmpty) {
      final config = ref.read(configProvider).valueOrNull;
      final dragMode = config?.dragMode ?? 'instant';
      if (dragMode == 'pending') {
        ref.read(pendingUploadProvider.notifier).addFiles(attachmentsList);
      } else {
        ref.read(uploadQueueProvider.notifier).addFiles(attachmentsList);
      }
      hasFiles = true;
    }

    // Switch to the appropriate tab
    if (hasFiles) {
      ref.read(selectedTabProvider.notifier).state = 1;
    } else if (hasText) {
      ref.read(selectedTabProvider.notifier).state = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Watch config and auto-connect when configured
    ref.listen<AsyncValue<dynamic>>(configProvider, (previous, next) {
      next.whenData((config) {
        if (_pendingSharedMedia.isNotEmpty) {
          final pending = List<SharedMedia>.of(_pendingSharedMedia);
          _pendingSharedMedia.clear();
          Future.microtask(() {
            if (mounted) {
              for (final media in pending) {
                _processSharedMedia(media);
              }
            }
          });
        }
        if (!_autoConnectAttempted && config.isConfigured) {
          _autoConnectAttempted = true;
          // Let server providers observe the loaded config before testing either
          // connection. Otherwise the files server can still appear null here.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _autoConnect();
          });
        }
      });
    });

    if (Platform.isWindows) {
      ref.listen<WindowsUpdateState>(windowsUpdateProvider, (_, next) {
        if (next.phase == WindowsUpdatePhase.ready) _maybeOfferWindowsUpdate();
      });
    } else if (Platform.isAndroid) {
      ref.listen<AndroidUpdateState>(androidUpdateProvider, (_, next) {
        if (next.phase == AndroidUpdatePhase.ready) _maybeOfferAndroidUpdate();
      });
    }

    // Keep Gotify event handling alive while the app is running.
    ref.watch(gotifyCoordinatorProvider);
    ref.watch(clipboardSyncProvider);
    if (_isDesktop) ref.watch(localUploadApiProvider);

    // Watch theme settings
    final themeMode = ref.watch(themeModeProvider);
    final primaryColor = ref.watch(primaryColorProvider);
    final useDynamicColor = ref.watch(useDynamicColorProvider);
    final localeString = ref.watch(localeProvider);

    // Convert string theme mode to ThemeMode enum
    ThemeMode flutterThemeMode;
    switch (themeMode) {
      case 'light':
        flutterThemeMode = ThemeMode.light;
      case 'dark':
        flutterThemeMode = ThemeMode.dark;
      default:
        flutterThemeMode = ThemeMode.system;
    }

    // Convert locale string to Locale object
    Locale? appLocale;
    if (localeString != 'system') {
      appLocale = Locale(localeString);
    }

    return DynamicColorBuilder(
      builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
        ColorScheme lightColorScheme;
        ColorScheme darkColorScheme;

        // Use dynamic color if available and enabled
        if (useDynamicColor && lightDynamic != null && darkDynamic != null) {
          lightColorScheme = lightDynamic.harmonized();
          darkColorScheme = darkDynamic.harmonized();
        } else {
          // Fall back to seed color
          final seedColor = Color(primaryColor);
          lightColorScheme = ColorScheme.fromSeed(
            seedColor: seedColor,
            brightness: Brightness.light,
          );
          darkColorScheme = ColorScheme.fromSeed(
            seedColor: seedColor,
            brightness: Brightness.dark,
          );
        }

        String? fontFamily;
        if (Platform.isWindows) {
          final effectiveLocale = localeString == 'system'
              ? Platform.localeName
              : localeString;
          if (effectiveLocale.startsWith('zh')) {
            fontFamily = 'Microsoft YaHei UI';
          } else {
            fontFamily = 'Segoe UI Variable Display';
          }
        }

        final lightInputBorder = OutlineInputBorder(
          borderSide: BorderSide(color: lightColorScheme.secondaryContainer),
          borderRadius: BorderRadius.circular(5),
        );

        final darkInputBorder = OutlineInputBorder(
          borderSide: BorderSide(color: darkColorScheme.secondaryContainer),
          borderRadius: BorderRadius.circular(5),
        );

        return MaterialApp(
          navigatorKey: _rootNavigatorKey,
          title: 'RemoteSend',
          debugShowCheckedModeBanner: false,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('en'), Locale('zh')],
          locale: appLocale,
          theme: ThemeData(
            colorScheme: lightColorScheme,
            useMaterial3: true,
            inputDecorationTheme: InputDecorationTheme(
              filled: true,
              fillColor: lightColorScheme.secondaryContainer,
              border: lightInputBorder,
              focusedBorder: lightInputBorder,
              enabledBorder: lightInputBorder,
              contentPadding: const EdgeInsets.symmetric(
                vertical: 0,
                horizontal: 10,
              ),
            ),
            elevatedButtonTheme: ElevatedButtonThemeData(
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
              ),
            ),
            textButtonTheme: TextButtonThemeData(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
              ),
            ),
            fontFamily: fontFamily,
          ),
          darkTheme: ThemeData(
            colorScheme: darkColorScheme,
            useMaterial3: true,
            navigationBarTheme: const NavigationBarThemeData(
              iconTheme: WidgetStatePropertyAll(
                IconThemeData(color: Colors.white),
              ),
            ),
            inputDecorationTheme: InputDecorationTheme(
              filled: true,
              fillColor: darkColorScheme.secondaryContainer,
              border: darkInputBorder,
              focusedBorder: darkInputBorder,
              enabledBorder: darkInputBorder,
              contentPadding: const EdgeInsets.symmetric(
                vertical: 0,
                horizontal: 10,
              ),
            ),
            elevatedButtonTheme: ElevatedButtonThemeData(
              style: ElevatedButton.styleFrom(
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
              ),
            ),
            textButtonTheme: TextButtonThemeData(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
              ),
            ),
            fontFamily: fontFamily,
          ),
          themeMode: flutterThemeMode,
          home: _buildAppWithDropTarget(),
        );
      },
    );
  }

  Widget _buildAppWithDropTarget() {
    final connectionStatus = ref.watch(filesConnectionStatusProvider);
    final isConnected =
        connectionStatus.state == WebDavConnectionState.connected;

    void setDragging(bool value) {
      if (mounted && _isDragging != value) setState(() => _isDragging = value);
    }

    final child = Stack(
      children: [
        const HomeScreen(),
        // Global drag overlay
        if (_isDragging)
          Positioned.fill(
            child: Builder(
              builder: (context) {
                final l10n = AppLocalizations.of(context);
                return Material(
                  color: Colors.black.withAlpha(150),
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.all(32),
                      decoration: BoxDecoration(
                        color: isConnected ? Colors.blue : Colors.orange,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isConnected ? Icons.cloud_upload : Icons.cloud_off,
                            size: 64,
                            color: Colors.white,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            isConnected
                                ? (l10n?.dropFilesToUpload ??
                                      'Drop files here to upload')
                                : (l10n?.connectToWebDavFirst ??
                                      'Connect to WebDAV first'),
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                          if (!isConnected) ...[
                            const SizedBox(height: 8),
                            Text(
                              l10n?.goToSettingsToConfigureConnection ??
                                  'Go to Settings to configure connection',
                              style: const TextStyle(
                                fontSize: 14,
                                color: Colors.white70,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );

    if (Platform.isWindows) {
      // super_native_extensions owns the HWND drop target on Windows, which
      // supersedes desktop_drop's OLE target. Handle external CF_HDROP files
      // through the same native DropRegion used by internal RemoteSend drags.
      return DropRegion(
        formats: const [Formats.fileUri],
        onDropOver: (event) {
          if (event.session.items.any((item) => item.localData != null)) {
            return DropOperation.none;
          }
          return event.session.items.any(
                (item) => item.canProvide(Formats.fileUri),
              )
              ? DropOperation.copy
              : DropOperation.none;
        },
        onDropEnter: (_) => setDragging(true),
        onDropLeave: (_) => setDragging(false),
        onDropEnded: (_) => setDragging(false),
        onPerformDrop: (event) async {
          setDragging(false);
          // Request the file URIs while the native drop session is alive, but
          // do not wait for reading or uploading in the OLE drop callback.
          final pendingFiles = readNativeDroppedFiles(event.session);
          unawaited(_finishNativeDrop(pendingFiles, _externalDropBasePath));
        },
        child: child,
      );
    }

    return DropTarget(
      onDragEntered: (_) => setDragging(true),
      onDragExited: (_) => setDragging(false),
      onDragDone: (details) {
        setDragging(false);
        _handleDroppedFiles(
          details.files,
          remoteBasePath: _externalDropBasePath,
        );
      },
      child: child,
    );
  }

  String get _externalDropBasePath {
    final filesTabActive = ref.read(selectedTabProvider) == 1;
    return externalDropUploadBasePath(
      filesTabActive: filesTabActive,
      currentPath: filesTabActive ? ref.read(fileListProvider).currentPath : '',
    );
  }

  Future<void> _finishNativeDrop(
    Future<List<XFile>> pendingFiles,
    String remoteBasePath,
  ) async {
    try {
      final files = await pendingFiles;
      await validateNativeDroppedFiles(files);
      if (mounted) {
        await _handleDroppedFiles(files, remoteBasePath: remoteBasePath);
      }
    } on IncompleteNativeFileDrop {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.fileDropIncomplete),
          backgroundColor: Colors.red,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n?.error(error.toString()) ?? 'Error: $error'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _showNotConnectedMessage() {
    // Use a global key or context to show snackbar
    // Since we're at the app level, we need to use ScaffoldMessenger
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = this.context;
      if (context.mounted) {
        final l10n = AppLocalizations.of(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n?.connectToWebDavFirstToUploadFiles ??
                  'Connect to WebDAV first to upload files',
            ),
            backgroundColor: Colors.orange,
          ),
        );
      }
    });
  }

  Future<void> _handleDroppedFiles(
    List<XFile> xFiles, {
    required String remoteBasePath,
  }) async {
    if (xFiles.isEmpty) return;

    final config = ref.read(configProvider).valueOrNull;
    final dragMode = config?.dragMode ?? 'instant';

    try {
      final filePaths = <String>[];
      final folderPaths = <String>[];

      for (final xFile in xFiles) {
        final path = xFile.path;
        if (await FileSystemEntity.isDirectory(path)) {
          folderPaths.add(path);
        } else if (await FileSystemEntity.isFile(path)) {
          filePaths.add(path);
        }
      }

      final allPaths = [...filePaths, ...folderPaths];
      if (allPaths.isEmpty) return;

      if (dragMode == 'pending') {
        ref.read(pendingUploadProvider.notifier).addFiles(allPaths);
        // Switch to file depot tab
        ref.read(selectedTabProvider.notifier).state = 1;
        return;
      }

      // Instant mode: upload directly
      int addedCount = 0;

      if (filePaths.isNotEmpty) {
        await ref
            .read(uploadQueueProvider.notifier)
            .addFiles(filePaths, remoteBasePath: remoteBasePath);
        addedCount += filePaths.length;
      }

      for (final folderPath in folderPaths) {
        await ref
            .read(uploadQueueProvider.notifier)
            .addFolder(folderPath, remoteParentPath: remoteBasePath);
        addedCount++;
      }

      if (addedCount > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) {
            final l10n = AppLocalizations.of(context);
            String message;
            if (folderPaths.isEmpty) {
              message =
                  l10n?.addedFilesToQueue(filePaths.length) ??
                  'Added ${filePaths.length} file(s) to upload queue';
            } else if (filePaths.isEmpty) {
              message =
                  l10n?.addedFolders(folderPaths.length) ??
                  'Added ${folderPaths.length} folder(s) to upload queue';
            } else {
              message =
                  l10n?.addedFilesAndFolders(
                    filePaths.length,
                    folderPaths.length,
                  ) ??
                  'Added ${filePaths.length} file(s) and ${folderPaths.length} folder(s) to upload queue';
            }

            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(message), backgroundColor: Colors.green),
            );
          }
        });
      }
    } catch (e) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          final l10n = AppLocalizations.of(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n?.error(e.toString()) ?? 'Error: $e'),
              backgroundColor: Colors.red,
            ),
          );
        }
      });
    }
  }

  Future<void> _autoConnect() async {
    final config = ref.read(configProvider).valueOrNull;
    if (config == null) return;

    // The two services are independent; a slow/unreachable text server must
    // not postpone the first connection attempt for the files server.
    await Future.wait([
      if (config.activeTextServer?.isConfigured ?? false)
        _connectAtStartup(forText: true, serverId: config.activeTextServer!.id),
      if (config.isFilesConfigured)
        _connectAtStartup(
          forText: false,
          serverId: config.activeFilesServer!.id,
        ),
    ]);
  }

  Future<void> _connectAtStartup({
    required bool forText,
    required String serverId,
  }) async {
    final provider = forText
        ? textConnectionStatusProvider
        : filesConnectionStatusProvider;
    final notifier = ref.read(provider.notifier);
    final connected = await notifier.testConnection(maxAttempts: 3);
    if (!connected || !mounted) return;
    final currentServerId = forText
        ? ref.read(activeTextServerProvider)?.id
        : ref.read(activeFilesServerProvider)?.id;
    if (serverId == currentServerId) {
      await notifier.initializeFolderStructure();
    }
  }
}

class _WindowCloseHandler with WindowListener {
  final WindowService windowService;
  _WindowCloseHandler(this.windowService);

  void _saveState() async {
    try {
      final isMaximized = await windowManager.isMaximized();
      final frame = await windowManager.getBounds();
      await windowService.save(
        WindowState.fromRect(frame, isMaximized: isMaximized),
      );
    } catch (_) {}
  }

  void saveCurrentState() => _saveState();

  @override
  void onWindowResize() => _saveState();

  @override
  void onWindowMove() => _saveState();

  @override
  void onWindowMaximize() => _saveState();

  @override
  void onWindowUnmaximize() => _saveState();
}
