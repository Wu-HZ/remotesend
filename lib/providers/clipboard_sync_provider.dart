import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import '../models/app_config.dart';
import '../models/clipboard_sync.dart';
import '../models/gotify_text_message.dart';
import '../services/clipboard_sync_engine.dart';
import '../services/clipboard_sync_platform.dart';
import 'config_provider.dart';

final clipboardSyncPlatformProvider = Provider(
  (ref) => const ClipboardSyncPlatform(),
);
final clipboardSyncProvider =
    StateNotifierProvider<ClipboardSyncController, ClipboardSyncUiState>((ref) {
      final controller = ClipboardSyncController(
        ref.read(clipboardSyncPlatformProvider),
      );
      ref.listen(configProvider, (previous, next) {
        final app = next.valueOrNull;
        if (app == null) return;
        unawaited(controller.configureConnection(app));
      }, fireImmediately: true);
      return controller;
    });
final clipboardSyncEnabledProvider = Provider(
  (ref) => ref.watch(clipboardSyncProvider).config?.enabled ?? false,
);

class ClipboardSyncUiState {
  const ClipboardSyncUiState({
    this.loaded = false,
    this.busy = false,
    this.config,
    this.status = const ClipboardSyncStatus(),
    this.error,
  });
  final bool loaded, busy;
  final ClipboardSyncConfig? config;
  final ClipboardSyncStatus status;
  final String? error;
  ClipboardSyncUiState copyWith({
    bool? loaded,
    bool? busy,
    ClipboardSyncConfig? config,
    ClipboardSyncStatus? status,
    String? error,
    bool clearError = false,
  }) => ClipboardSyncUiState(
    loaded: loaded ?? this.loaded,
    busy: busy ?? this.busy,
    config: config ?? this.config,
    status: status ?? this.status,
    error: clearError ? null : error ?? this.error,
  );
}

typedef ClipboardSyncEngineBuilder =
    ClipboardSyncEngine Function(
      ClipboardSyncConfig config,
      void Function(ClipboardSyncStatus) onStatus,
    );

class ClipboardSyncController extends StateNotifier<ClipboardSyncUiState> {
  ClipboardSyncController(
    this.platform, {
    bool? android,
    Future<bool> Function()? canResumeAndroid,
    ClipboardSyncEngineBuilder? desktopEngineBuilder,
  }) : _android = android ?? Platform.isAndroid,
       _desktopEngineBuilder = desktopEngineBuilder,
       _canResumeAndroid =
           canResumeAndroid ??
           (() async =>
               !Platform.isAndroid ||
               (await Permission.notification.status).isGranted),
       super(const ClipboardSyncUiState());
  final bool _android;
  final Future<bool> Function() _canResumeAndroid;
  final ClipboardSyncEngineBuilder? _desktopEngineBuilder;
  final ClipboardSyncPlatform platform;
  StreamSubscription<ClipboardSyncStatus>? _status;
  ClipboardSyncEngine? _engine;
  bool _initializing = false;
  int _operation = 0;
  int _pendingRenames = 0;
  AppConfig? _app;
  late Future<void> _desktopQueue = Future<void>.value();
  late Future<void> _desktopShutdown = Future<void>.value();
  Timer? _desktopRetry;
  bool _desktopLoaded = false,
      _desktopNeedsSave = false,
      _desktopStopPending = false;

  // On Windows enabled is the user's durable choice, not engine health. Keep
  // native Android service ownership/permission behavior separate below.
  Future<void> _enqueueDesktop(Future<void> Function() action) {
    _desktopQueue = _desktopQueue
        .then((_) async {
          if (mounted) await action();
        })
        .catchError((Object _) {
          if (!mounted) return;
          state = state.copyWith(busy: false, error: 'platform_failed');
          _scheduleDesktopRetry();
        });
    return _desktopQueue;
  }

  bool _sameDesktopSession(ClipboardSyncConfig config, AppConfig app) =>
      gotifyTextIdentity(config.gotify) == gotifyTextIdentity(app.gotify) &&
      config.gotify.enabled == app.gotify.enabled &&
      _sameDesktopTargets(
        config.gotify.targetDeviceIds,
        app.gotify.targetDeviceIds,
      ) &&
      config.name == app.localName;

  bool _sameDesktopTargets(List<String> a, List<String> b) {
    final targets = a.toSet();
    return targets.length == b.toSet().length && targets.containsAll(b);
  }

  void _retireDesktopEngine() {
    final engine = _engine;
    _engine = null; // Fence late callbacks before beginning asynchronous stop.
    if (engine == null) return;
    // stop() immediately closes the engine's generation, so a changed target
    // or identity cannot keep sending while it waits for the operation queue.
    final stopped = engine.stop(report: false).catchError((Object _) {});
    _desktopShutdown = _desktopShutdown.then((_) => stopped);
  }

  void _scheduleDesktopRetry() {
    if (!mounted || _desktopRetry?.isActive == true) return;
    final token = _operation;
    _desktopRetry = Timer(const Duration(seconds: 3), () {
      _desktopRetry = null;
      if (!mounted || token != _operation) return;
      unawaited(
        _enqueueDesktop(() async {
          if (token != _operation) return;
          if (state.status.phase == 'error' ||
              state.status.phase == 'stopped') {
            _retireDesktopEngine();
          }
          await _configureDesktop();
        }),
      );
    });
  }

  Future<bool> _saveDesktop(ClipboardSyncConfig config) async {
    _desktopNeedsSave = true;
    try {
      await platform.save(config);
      _desktopNeedsSave = false;
      return true;
    } catch (_) {
      if (mounted) {
        state = state.copyWith(busy: false, error: 'platform_failed');
        _scheduleDesktopRetry();
      }
      return false;
    }
  }

  Future<void> _configureDesktop() async {
    await _desktopShutdown;
    if (!mounted) return;
    ClipboardSyncConfig? saved = state.config;
    if (!_desktopLoaded) {
      try {
        saved = await platform.load();
        if (!mounted) return;
        _desktopLoaded = true;
      } catch (_) {
        if (!mounted) return;
        state = ClipboardSyncUiState(
          loaded: true,
          config: ClipboardSyncConfig(
            gotify: _app!.gotify,
            name: _app!.localName,
          ),
          error: 'platform_failed',
          status: const ClipboardSyncStatus(phase: 'error'),
        );
        _scheduleDesktopRetry();
        return; // Never overwrite a vault we failed to read with enabled=false.
      }
    }
    final app = _app!;
    final identityChanged =
        saved != null &&
        gotifyTextIdentity(saved.gotify) != gotifyTextIdentity(app.gotify);
    final config =
        (saved ?? ClipboardSyncConfig(gotify: app.gotify, name: app.localName))
            .copyWith(
              gotify: app.gotify,
              name: app.localName,
              // New credentials/server/device identity still require explicit consent.
              enabled: saved?.enabled == true && !identityChanged,
            );
    if (saved != null && !_sameDesktopSession(saved, app)) {
      _retireDesktopEngine();
    }
    final needsSave =
        _desktopNeedsSave ||
        saved != null &&
            (saved.gotify != config.gotify ||
                saved.name != config.name ||
                saved.enabled != config.enabled);
    state = ClipboardSyncUiState(
      loaded: true,
      config: config,
      status: _engine != null ? state.status : const ClipboardSyncStatus(),
      error: identityChanged && saved.enabled ? 'connection_changed' : null,
    );
    if (needsSave && !await _saveDesktop(config)) return;
    if (!mounted || !_sameDesktopSession(config, _app!)) return;
    if (config.enabled) await _startDesktop(persist: false);
  }

  Future<void> _startDesktop({bool persist = true}) async {
    if (_desktopStopPending) return;
    final token = _operation;
    _desktopRetry?.cancel();
    _desktopRetry = null;
    if (!_desktopLoaded) {
      await _configureDesktop();
      if (!_desktopLoaded || !mounted) return;
    }
    final config = state.config;
    if (config == null) return;
    if (!config.valid) {
      state = state.copyWith(
        busy: false,
        error: 'settings_invalid',
        status: const ClipboardSyncStatus(phase: 'paused'),
      );
      return;
    }
    if (_engine != null) return;
    final enabled = config.copyWith(enabled: true);
    state = state.copyWith(config: enabled, busy: true, clearError: true);
    if ((persist || _desktopNeedsSave) && !await _saveDesktop(enabled)) return;
    await _desktopShutdown;
    if (!mounted) return;
    if (_desktopStopPending ||
        token != _operation ||
        !_sameDesktopSession(enabled, _app!)) {
      state = state.copyWith(busy: false);
      return;
    }
    try {
      late final ClipboardSyncEngine engine;
      void onStatus(ClipboardSyncStatus status) {
        if (!mounted || !identical(_engine, engine)) return;
        state = state.copyWith(status: status, clearError: true);
        if (status.phase == 'error' || status.phase == 'stopped') {
          _scheduleDesktopRetry();
        }
      }

      engine =
          _desktopEngineBuilder?.call(enabled, onStatus) ??
          ClipboardSyncEngine(
            config: enabled,
            clipboard: PlatformSyncClipboard(
              locale: () => _app?.locale ?? 'system',
            ),
            onStatus: onStatus,
          );
      _engine = engine;
      state = state.copyWith(
        status: const ClipboardSyncStatus(phase: 'connecting'),
      );
      await engine.start();
      if (mounted) state = state.copyWith(busy: false);
    } catch (_) {
      _retireDesktopEngine();
      if (!mounted) return;
      state = state.copyWith(
        busy: false,
        error: 'startup_failed',
        status: const ClipboardSyncStatus(
          phase: 'error',
          error: 'startup_failed',
        ),
      );
      _scheduleDesktopRetry();
    }
  }

  Future<void> _stopDesktop() async {
    // A start may have been queued before the stop request reached us.
    _retireDesktopEngine();
    await _desktopShutdown;
    if (!mounted) return;
    final config =
        (state.config ??
                ClipboardSyncConfig(
                  gotify: _app!.gotify,
                  name: _app!.localName,
                ))
            .copyWith(enabled: false);
    _desktopLoaded = true;
    state = ClipboardSyncUiState(loaded: true, config: config, busy: true);
    if (await _saveDesktop(config) && mounted) {
      state = state.copyWith(busy: false, clearError: true);
    }
  }

  Future<void> configureConnection(AppConfig app) async {
    _app = app;
    if (!_android) {
      if (state.config != null && !_sameDesktopSession(state.config!, app)) {
        ++_operation;
        _desktopRetry?.cancel();
        _retireDesktopEngine();
      }
      return _enqueueDesktop(_configureDesktop);
    }
    if (!state.loaded) {
      if (_initializing) return;
      _initializing = true;
      try {
        final saved = await platform.load();
        if (!mounted) return;
        final current = _app!;
        var status = const ClipboardSyncStatus();
        if (_android) {
          status = await platform.status();
          _status = platform.statuses.listen(
            _nativeStatus,
            onError: (Object _) {
              if (mounted) state = state.copyWith(error: 'platform_failed');
            },
          );
        }
        if (!mounted) return;
        final mismatch =
            saved != null &&
            (gotifyTextIdentity(saved.gotify) !=
                    gotifyTextIdentity(current.gotify) ||
                !current.gotify.enabled ||
                !_sameTargets(
                  saved.gotify.targetDeviceIds,
                  current.gotify.targetDeviceIds,
                ));
        final updated =
            (saved ??
                    ClipboardSyncConfig(
                      gotify: current.gotify,
                      name: current.localName,
                    ))
                .copyWith(gotify: current.gotify, name: current.localName);
        // The encrypted enabled flag is the user's previous choice, not a
        // snapshot of whether this process happens to have a running engine.
        final shouldResume =
            saved?.enabled == true && !mismatch && updated.valid;
        final config = updated.copyWith(enabled: shouldResume);
        if (_android && status.running && !shouldResume) {
          await platform.stopAndroid();
          status = const ClipboardSyncStatus();
        }
        if (saved != null && !(status.running && shouldResume)) {
          // Never overwrite a concurrently stopped native owner's enabled flag.
          // A running session's name is updated through the atomic native path.
          await platform.save(config);
        }
        if (!mounted) return;
        final alreadyRunning = _android && status.running && shouldResume;
        state = ClipboardSyncUiState(
          loaded: true,
          busy: shouldResume && !alreadyRunning,
          config: config.copyWith(enabled: alreadyRunning),
          status: status,
        );
        if (alreadyRunning && saved?.name != current.localName) {
          await _renameAndroid(current.localName);
        }
        if (shouldResume && !alreadyRunning) {
          if (_android && !await _canResumeAndroid()) {
            final disabled = config.copyWith(enabled: false);
            await platform.save(disabled);
            if (mounted) {
              state = state.copyWith(
                busy: false,
                config: disabled,
                error: 'notification_permission',
              );
            }
            return;
          }
          if (mounted) await _start(restoring: true);
        }
      } on MissingPluginException {
        if (mounted) {
          state = ClipboardSyncUiState(
            loaded: true,
            config: ClipboardSyncConfig(
              gotify: app.gotify,
              name: app.localName,
            ),
          );
        }
      } catch (_) {
        if (mounted) {
          state = ClipboardSyncUiState(
            loaded: true,
            error: 'platform_failed',
            config: ClipboardSyncConfig(
              gotify: app.gotify,
              name: app.localName,
            ),
          );
        }
      } finally {
        _initializing = false;
      }
      return;
    }
    final old = state.config;
    if (old != null &&
        (gotifyTextIdentity(old.gotify) != gotifyTextIdentity(app.gotify) ||
            old.gotify.enabled != app.gotify.enabled ||
            !_sameTargets(
              old.gotify.targetDeviceIds,
              app.gotify.targetDeviceIds,
            ))) {
      await stop(force: true);
      if (!mounted) return;
      final cfg = old.copyWith(
        enabled: false,
        gotify: app.gotify,
        name: app.localName,
      );
      try {
        await platform.save(cfg);
      } catch (_) {}
      if (mounted) state = state.copyWith(config: cfg);
    } else if (old != null && old.name != app.localName) {
      await _renameAndroid(app.localName);
    }
  }

  Future<void> _renameAndroid(String name) async {
    final token = ++_operation;
    ++_pendingRenames;
    try {
      final updated = await platform.renameAndroid(name);
      if (mounted && token == _operation && updated != null) {
        state = state.copyWith(config: updated, clearError: true);
      }
    } catch (_) {
      if (mounted && token == _operation) {
        state = state.copyWith(error: 'platform_failed');
      }
    } finally {
      --_pendingRenames;
    }
  }

  bool _sameTargets(List<String> a, List<String> b) {
    final left = a.toSet(), right = b.toSet();
    return left.length == right.length && left.containsAll(right);
  }

  void _nativeStatus(ClipboardSyncStatus status) {
    if (!mounted) return;
    if (_android &&
        _pendingRenames > 0 &&
        (status.phase == 'error' || status.phase == 'stopped')) {
      ++_operation;
    }
    state = state.copyWith(
      status: status,
      config: status.phase == 'error'
          ? state.config?.copyWith(enabled: false)
          : null,
      busy: status.phase == 'error' ? false : null,
    );
    if (status.phase == 'error' || status.phase == 'stopped') {
      final token = _operation;
      unawaited(() async {
        try {
          final cfg = await platform.load();
          if (mounted &&
              token == _operation &&
              !state.busy &&
              state.status.phase == status.phase &&
              cfg != null &&
              !cfg.enabled) {
            state = state.copyWith(config: cfg);
          }
        } catch (_) {}
      }());
    }
  }

  Future<void> start() {
    if (_android) return _start();
    _desktopStopPending = false;
    return _enqueueDesktop(() => _startDesktop());
  }

  Future<void> _start({bool restoring = false}) async {
    if ((state.busy && !restoring) || state.config?.enabled == true) return;
    final cfg = state.config;
    if (cfg == null || !cfg.valid) {
      state = state.copyWith(error: 'settings_invalid');
      return;
    }
    final enabled = cfg.copyWith(enabled: true);
    final token = ++_operation;
    state = state.copyWith(busy: true, clearError: true);
    try {
      await platform.save(enabled);
      if (!mounted || token != _operation) return;
      state = state.copyWith(
        config: enabled,
        status: const ClipboardSyncStatus(phase: 'connecting'),
      );
      if (_android) {
        await platform.startAndroid();
      } else {
        late final ClipboardSyncEngine engine;
        void onEngineStatus(ClipboardSyncStatus status) {
          if (mounted && identical(_engine, engine)) {
            state = state.copyWith(status: status);
          }
        }

        engine =
            _desktopEngineBuilder?.call(enabled, onEngineStatus) ??
            ClipboardSyncEngine(
              config: enabled,
              clipboard: PlatformSyncClipboard(
                locale: () => _app?.locale ?? 'system',
              ),
              onStatus: onEngineStatus,
            );
        _engine = engine;
        await engine.start();
      }
      if (mounted && token == _operation) state = state.copyWith(busy: false);
    } catch (_) {
      if (!mounted || token != _operation) return;
      await _engine?.stop(report: false);
      _engine = null;
      try {
        if (_android) await platform.stopAndroid();
        await platform.save(cfg.copyWith(enabled: false));
      } catch (_) {}
      if (mounted) {
        state = state.copyWith(
          busy: false,
          config: cfg.copyWith(enabled: false),
          error: 'startup_failed',
          status: const ClipboardSyncStatus(
            phase: 'error',
            error: 'startup_failed',
          ),
        );
      }
    }
  }

  Future<void> stop({bool force = false}) async {
    if (!_android) {
      _desktopStopPending = true;
      ++_operation;
      _desktopRetry?.cancel();
      _retireDesktopEngine();
      return _enqueueDesktop(_stopDesktop);
    }
    if (state.busy && state.config?.enabled != true && !force) return;
    ++_operation;
    state = state.copyWith(busy: true, clearError: true);
    try {
      await _engine?.stop();
      _engine = null;
      if (_android) await platform.stopAndroid();
      final cfg = state.config?.copyWith(enabled: false);
      if (cfg != null) await platform.save(cfg);
      if (mounted) {
        state = state.copyWith(
          config: cfg,
          busy: false,
          status: const ClipboardSyncStatus(),
        );
      }
    } catch (_) {
      if (mounted) {
        state = state.copyWith(
          busy: false,
          config: state.config?.copyWith(enabled: false),
          error: 'platform_failed',
        );
      }
    }
  }

  @override
  void dispose() {
    ++_operation;
    _desktopRetry?.cancel();
    unawaited(_status?.cancel());
    final engine = _engine;
    _engine = null;
    if (engine != null) unawaited(engine.stop(report: false));
    // Android service intentionally survives UI/Activity disposal.
    super.dispose();
  }
}
