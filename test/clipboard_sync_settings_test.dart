import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/l10n/app_localizations.dart';
import 'package:remote_send/models/app_config.dart';
import 'package:remote_send/models/clipboard_sync.dart';
import 'package:remote_send/models/gotify_models.dart';
import 'package:remote_send/providers/clipboard_sync_provider.dart';
import 'package:remote_send/providers/gotify_provider.dart';
import 'package:remote_send/screens/clipboard_sync_screen.dart';
import 'package:remote_send/services/clipboard_sync_platform.dart';
import 'package:remote_send/services/clipboard_sync_engine.dart';

class _Platform extends ClipboardSyncPlatform {
  ClipboardSyncConfig? saved;
  ClipboardSyncStatus current = const ClipboardSyncStatus();
  final stream = StreamController<ClipboardSyncStatus>.broadcast(sync: true);
  int starts = 0, stops = 0, saves = 0;
  bool failOnStart = false, failOnSave = false, failOnLoad = false;
  Completer<void>? loadGate, saveGate;
  @override
  Future<ClipboardSyncConfig?> load() async {
    await loadGate?.future;
    if (failOnLoad) throw StateError('storage unavailable');
    return saved;
  }

  @override
  Future<void> save(ClipboardSyncConfig cfg) async {
    saves++;
    await saveGate?.future;
    if (failOnSave) throw StateError('storage unavailable');
    saved = ClipboardSyncConfig.fromJson(cfg.toJson());
  }

  @override
  Stream<ClipboardSyncStatus> get statuses => stream.stream;
  @override
  Future<ClipboardSyncStatus> status() async => current;
  @override
  Future<void> startAndroid() async {
    starts++;
    if (failOnStart) throw StateError('service unavailable');
    current = const ClipboardSyncStatus(phase: 'waiting');
    stream.add(current);
  }

  @override
  Future<void> stopAndroid() async {
    stops++;
    saved = saved?.copyWith(enabled: false);
    current = const ClipboardSyncStatus();
    stream.add(current);
  }
}

class _Engine extends ClipboardSyncEngine {
  _Engine(
    ClipboardSyncConfig config,
    void Function(ClipboardSyncStatus) onStatus,
  ) : super(config: config, clipboard: _NoClipboard(), onStatus: onStatus);
  int starts = 0, stops = 0;
  bool failOnStart = false;
  Completer<void>? startGate;
  @override
  Future<void> start() async {
    starts++;
    await startGate?.future;
    if (failOnStart) throw StateError('startup unavailable');
    onStatus(const ClipboardSyncStatus(phase: 'waiting'));
  }

  @override
  Future<void> stop({bool report = true}) async {
    stops++;
  }
}

class _NoClipboard extends Fake implements SyncClipboard {}

class _Gotify extends StateNotifier<GotifyState> implements GotifyNotifier {
  _Gotify() : super(const GotifyState());
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

AppConfig _app() => AppConfig(
  localName: 'PC',
  gotify: GotifyConfig(
    enabled: true,
    serverUrl: 'https://gotify.invalid',
    appToken: 'app',
    clientToken: 'client',
    deviceId: 'local',
    targetDeviceIds: ['phone'],
  ),
);

Widget _screen(ProviderContainer container) => UncontrolledProviderScope(
  container: container,
  child: const MaterialApp(
    locale: Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: ClipboardSyncScreen(),
  ),
);

void main() {
  test(
    'old paired-key settings migrate without a key to the existing Gotify targets',
    () {
      final app = _app();
      final old = ClipboardSyncConfig.fromJson({
        'version': 1,
        'gotify': app.gotify.toJson(),
        'name': app.localName,
        'enabled': false,
        'send': true,
        'receive': true,
        'secret': 'rsclip1:old-unused-key',
        'peers': ['obsolete-peer-list'],
      });
      expect(old.valid, isTrue);
      expect(old.gotify.targetDeviceIds, ['phone']);
      expect(old.toJson()['version'], 2);
      expect(old.toJson().containsKey('secret'), isFalse);
      expect(old.toJson().containsKey('peers'), isFalse);
    },
  );

  test(
    'first launch stays off; active Android service survives UI restart; stop persists',
    () async {
      final platform = _Platform(), app = _app();
      var controller = ClipboardSyncController(platform, android: true);
      try {
        await controller.configureConnection(app);
        expect(platform.starts, 0);
        expect(controller.state.config!.gotify.targetDeviceIds, ['phone']);
        await controller.start();
        expect(platform.starts, 1);
        expect(controller.state.config!.enabled, isTrue);
        controller.dispose();
        expect(platform.stops, 0);
        controller = ClipboardSyncController(platform, android: true);
        await controller.configureConnection(app);
        expect(controller.state.config!.enabled, isTrue);
        expect(platform.starts, 1);
        await controller.stop();
        expect(platform.saved!.enabled, isFalse);
        expect(platform.stops, 1);
      } finally {
        controller.dispose();
        await platform.stream.close();
      }
    },
  );

  test(
    'previously enabled Android sync restarts after service/process exit',
    () async {
      final platform = _Platform(), app = _app();
      platform.saved = ClipboardSyncConfig(
        gotify: app.gotify,
        name: app.localName,
        enabled: true,
      );
      var controller = ClipboardSyncController(platform, android: true);
      try {
        await controller.configureConnection(app);
        expect(platform.starts, 1);
        expect(platform.saved!.enabled, isTrue);
        expect(controller.state.config!.enabled, isTrue);
        controller.dispose();
        platform.current =
            const ClipboardSyncStatus(); // Service was killed too.
        controller = ClipboardSyncController(platform, android: true);
        await controller.configureConnection(app);
        expect(platform.starts, 2);
        await controller.stop();
        expect(platform.saved!.enabled, isFalse);
        controller.dispose();
        controller = ClipboardSyncController(platform, android: true);
        await controller.configureConnection(app);
        expect(platform.starts, 2);
        expect(controller.state.config!.enabled, isFalse);
      } finally {
        controller.dispose();
        await platform.stream.close();
      }
    },
  );

  test(
    'Android resume does not silently request a revoked notification permission',
    () async {
      final platform = _Platform(), app = _app();
      platform.saved = ClipboardSyncConfig(
        gotify: app.gotify,
        name: app.localName,
        enabled: true,
      );
      final controller = ClipboardSyncController(
        platform,
        android: true,
        canResumeAndroid: () async => false,
      );
      try {
        await controller.configureConnection(app);
        expect(platform.starts, 0);
        expect(platform.saved!.enabled, isFalse);
        expect(controller.state.config!.enabled, isFalse);
        expect(controller.state.error, 'notification_permission');
      } finally {
        controller.dispose();
        await platform.stream.close();
      }
    },
  );

  test(
    'Windows recreates a saved active sync and does not resume after stop',
    () async {
      final platform = _Platform(), app = _app();
      platform.saved = ClipboardSyncConfig(
        gotify: app.gotify,
        name: app.localName,
        enabled: true,
      );
      final engines = <_Engine>[];
      ClipboardSyncController createController() => ClipboardSyncController(
        platform,
        android: false,
        desktopEngineBuilder: (config, onStatus) {
          final engine = _Engine(config, onStatus);
          engines.add(engine);
          return engine;
        },
      );
      var controller = createController();
      try {
        await controller.configureConnection(app);
        expect(engines.single.starts, 1);
        expect(controller.state.config!.enabled, isTrue);
        expect(platform.saved!.enabled, isTrue);
        controller.dispose();
        controller = createController();
        await controller.configureConnection(app);
        expect(engines.length, 2);
        expect(engines.last.starts, 1);
        await controller.stop();
        expect(platform.saved!.enabled, isFalse);
        controller.dispose();
        controller = createController();
        await controller.configureConnection(app);
        expect(engines.length, 2);
        expect(controller.state.config!.enabled, isFalse);
      } finally {
        controller.dispose();
        await platform.stream.close();
      }
    },
  );

  group('Windows sync remembers user intent separately from runtime', () {
    late _Platform platform;
    late AppConfig app;
    late ClipboardSyncController controller;
    late List<_Engine> engines;
    bool failOnStart = false;

    setUp(() {
      platform = _Platform();
      app = _app();
      engines = [];
      failOnStart = false;
      platform.saved = ClipboardSyncConfig(
        gotify: app.gotify,
        name: app.localName,
        enabled: true,
      );
      controller = ClipboardSyncController(
        platform,
        android: false,
        desktopEngineBuilder: (config, onStatus) {
          final engine = _Engine(config, onStatus)..failOnStart = failOnStart;
          engines.add(engine);
          return engine;
        },
      );
    });

    tearDown(() async {
      controller.dispose();
      await platform.stream.close();
    });

    test('startup does not rewrite an unchanged saved switch', () async {
      await controller.configureConnection(app);
      expect(platform.saves, 0);
      expect(controller.state.config!.enabled, isTrue);
    });

    test('target ordering alone does not stop an active session', () async {
      app = app.copyWith(
        gotify: app.gotify.copyWith(targetDeviceIds: ['phone', 'tablet']),
      );
      platform.saved = platform.saved!.copyWith(gotify: app.gotify);
      await controller.configureConnection(app);
      await controller.configureConnection(
        app.copyWith(
          gotify: app.gotify.copyWith(targetDeviceIds: ['tablet', 'phone']),
        ),
      );
      expect(controller.state.config!.enabled, isTrue);
      expect(platform.saved!.enabled, isTrue);
      expect(engines, hasLength(1));
      expect(engines.single.stops, 0);
    });

    test('new targets rebuild the session without disabling sync', () async {
      await controller.configureConnection(app);
      final next = app.copyWith(
        gotify: app.gotify.copyWith(targetDeviceIds: ['tablet']),
      );
      await controller.configureConnection(next);
      expect(engines, hasLength(2));
      expect(engines.first.stops, 1);
      expect(engines.last.config.gotify.targetDeviceIds, ['tablet']);
      expect(controller.state.config!.enabled, isTrue);
      expect(platform.saved!.enabled, isTrue);
      controller.dispose();
      controller = ClipboardSyncController(
        platform,
        android: false,
        desktopEngineBuilder: (config, onStatus) {
          final engine = _Engine(config, onStatus);
          engines.add(engine);
          return engine;
        },
      );
      await controller.configureConnection(next);
      expect(engines, hasLength(3));
      expect(controller.state.config!.enabled, isTrue);
    });

    test(
      'startup uses current targets while preserving saved choice',
      () async {
        platform.saved = platform.saved!.copyWith(
          gotify: app.gotify.copyWith(targetDeviceIds: ['old-phone']),
        );
        await controller.configureConnection(app);
        expect(engines.single.config.gotify.targetDeviceIds, ['phone']);
        expect(controller.state.config!.enabled, isTrue);
        expect(platform.saved!.enabled, isTrue);
      },
    );

    test(
      'disabled Gotify pauses the session, not the saved sync choice',
      () async {
        await controller.configureConnection(app);
        await controller.configureConnection(
          app.copyWith(gotify: app.gotify.copyWith(enabled: false)),
        );
        expect(engines.single.stops, 1);
        expect(controller.state.config!.enabled, isTrue);
        expect(platform.saved!.enabled, isTrue);
        expect(controller.state.status.phase, 'paused');
        await controller.configureConnection(app);
        expect(engines, hasLength(2));
        expect(controller.state.status.phase, 'waiting');
        expect(controller.state.error, isNull);
      },
    );

    test('name changes refresh the session without disabling it', () async {
      await controller.configureConnection(app);
      await controller.configureConnection(app.copyWith(localName: 'New PC'));
      expect(engines, hasLength(2));
      expect(engines.last.config.name, 'New PC');
      expect(platform.saved!.name, 'New PC');
      expect(platform.saved!.enabled, isTrue);
    });

    test(
      'old engine callbacks cannot disturb the replacement session',
      () async {
        await controller.configureConnection(app);
        final old = engines.single;
        await controller.configureConnection(
          app.copyWith(
            gotify: app.gotify.copyWith(targetDeviceIds: ['tablet']),
          ),
        );
        old.onStatus(
          const ClipboardSyncStatus(phase: 'error', error: 'old_error'),
        );
        expect(controller.state.status.phase, 'waiting');
        expect(controller.state.status.error, isNull);
        expect(controller.state.config!.enabled, isTrue);
      },
    );

    test(
      'startup with a different identity does not resume the old consent',
      () async {
        platform.saved = platform.saved!.copyWith(
          gotify: app.gotify.copyWith(clientToken: 'previous-client'),
        );
        await controller.configureConnection(app);
        expect(engines, isEmpty);
        expect(platform.saved!.enabled, isFalse);
        expect(controller.state.error, 'connection_changed');
      },
    );

    test('identity changes still require explicit consent', () async {
      await controller.configureConnection(app);
      await controller.configureConnection(
        app.copyWith(gotify: app.gotify.copyWith(appToken: 'different-app')),
      );
      expect(engines.single.stops, 1);
      expect(controller.state.config!.enabled, isFalse);
      expect(platform.saved!.enabled, isFalse);
      expect(controller.state.error, 'connection_changed');
    });

    testWidgets('failed vault reads never overwrite the saved choice', (
      tester,
    ) async {
      platform.failOnLoad = true;
      await controller.configureConnection(app);
      expect(platform.saves, 0);
      expect(platform.saved!.enabled, isTrue);
      expect(controller.state.error, 'platform_failed');
      platform.failOnLoad = false;
      await tester.pump(const Duration(seconds: 3));
      expect(engines, hasLength(1));
      expect(controller.state.config!.enabled, isTrue);
      expect(platform.saves, 0);
    });

    testWidgets('failed startup preserves the switch and retries', (
      tester,
    ) async {
      failOnStart = true;
      await controller.configureConnection(app);
      expect(platform.saved!.enabled, isTrue);
      expect(controller.state.config!.enabled, isTrue);
      expect(controller.state.busy, isFalse);
      expect(controller.state.error, 'startup_failed');
      failOnStart = false;
      await tester.pump(const Duration(seconds: 3));
      expect(engines, hasLength(2));
      expect(engines.first.stops, 1);
      expect(controller.state.status.phase, 'waiting');
      expect(controller.state.error, isNull);
    });

    testWidgets('explicit stop cancels a pending automatic retry', (
      tester,
    ) async {
      failOnStart = true;
      await controller.configureConnection(app);
      await controller.stop();
      failOnStart = false;
      await tester.pump(const Duration(seconds: 6));
      expect(engines, hasLength(1));
      expect(platform.saved!.enabled, isFalse);
      expect(controller.state.config!.enabled, isFalse);
      expect(controller.state.status.phase, 'stopped');
    });

    testWidgets('runtime failure retries without losing the enabled choice', (
      tester,
    ) async {
      await controller.configureConnection(app);
      engines.single.onStatus(
        const ClipboardSyncStatus(
          phase: 'error',
          error: 'clipboard_unavailable',
        ),
      );
      expect(controller.state.config!.enabled, isTrue);
      await tester.pump(const Duration(seconds: 3));
      expect(engines, hasLength(2));
      expect(platform.saved!.enabled, isTrue);
      expect(controller.state.status.phase, 'waiting');
    });

    testWidgets('pending switch saves retry without discarding user intent', (
      tester,
    ) async {
      platform.saved = platform.saved!.copyWith(enabled: false);
      await controller.configureConnection(app);
      platform.failOnSave = true;
      await controller.start();
      expect(controller.state.config!.enabled, isTrue);
      expect(controller.state.error, 'platform_failed');
      expect(engines, isEmpty);
      platform.failOnSave = false;
      await tester.pump(const Duration(seconds: 3));
      expect(platform.saved!.enabled, isTrue);
      expect(engines, hasLength(1));
      platform.failOnSave = true;
      await controller.stop();
      expect(controller.state.config!.enabled, isFalse);
      platform.failOnSave = false;
      await tester.pump(const Duration(seconds: 3));
      expect(platform.saved!.enabled, isFalse);
      expect(engines, hasLength(1));
    });

    testWidgets('stop during a switch save cannot start a late engine', (
      tester,
    ) async {
      platform.saved = platform.saved!.copyWith(enabled: false);
      await controller.configureConnection(app);
      platform.saveGate = Completer<void>();
      final starting = controller.start();
      await tester.pump();
      expect(controller.state.busy, isTrue);
      final stopping = controller.stop();
      platform.saveGate!.complete();
      await Future.wait([starting, stopping]);
      expect(engines, isEmpty);
      expect(controller.state.config!.enabled, isFalse);
      expect(platform.saved!.enabled, isFalse);
    });

    test('stop during initial load prevents automatic restoration', () async {
      platform.loadGate = Completer<void>();
      final loading = controller.configureConnection(app);
      final stopping = controller.stop();
      platform.loadGate!.complete();
      await Future.wait([loading, stopping]);
      expect(engines, isEmpty);
      expect(controller.state.config!.enabled, isFalse);
      expect(platform.saved!.enabled, isFalse);
    });

    test(
      'configuration arriving during initial load uses the latest snapshot',
      () async {
        platform.loadGate = Completer<void>();
        final initial = controller.configureConnection(app);
        final latest = controller.configureConnection(
          app.copyWith(
            localName: 'Latest PC',
            gotify: app.gotify.copyWith(targetDeviceIds: ['tablet']),
          ),
        );
        platform.loadGate!.complete();
        await Future.wait([initial, latest]);
        expect(engines, hasLength(1));
        expect(engines.single.config.name, 'Latest PC');
        expect(engines.single.config.gotify.targetDeviceIds, ['tablet']);
        expect(platform.saved!.enabled, isTrue);
      },
    );
  });

  test(
    'failed automatic restart turns the saved switch off with an error',
    () async {
      final platform = _Platform()..failOnStart = true;
      final app = _app();
      platform.saved = ClipboardSyncConfig(
        gotify: app.gotify,
        name: app.localName,
        enabled: true,
      );
      final controller = ClipboardSyncController(platform, android: true);
      try {
        await controller.configureConnection(app);
        expect(platform.starts, 1);
        expect(platform.saved!.enabled, isFalse);
        expect(controller.state.config!.enabled, isFalse);
        expect(controller.state.error, 'startup_failed');
      } finally {
        controller.dispose();
        await platform.stream.close();
      }
    },
  );

  test(
    'changed Gotify targets never auto-resume an old Android session',
    () async {
      final platform = _Platform(), app = _app();
      platform.saved = ClipboardSyncConfig(
        gotify: app.gotify.copyWith(targetDeviceIds: ['old-phone']),
        name: app.localName,
        enabled: true,
      );
      platform.current = const ClipboardSyncStatus(phase: 'running');
      final controller = ClipboardSyncController(platform, android: true);
      try {
        await controller.configureConnection(app);
        expect(platform.stops, 1);
        expect(platform.starts, 0);
        expect(platform.saved!.enabled, isFalse);
        expect(platform.saved!.gotify.targetDeviceIds, ['phone']);
      } finally {
        controller.dispose();
        await platform.stream.close();
      }
    },
  );

  test(
    'changing Gotify credentials or targets stops the old service',
    () async {
      final platform = _Platform(), app = _app();
      final controller = ClipboardSyncController(platform, android: true);
      try {
        await controller.configureConnection(app);
        await controller.start();
        await controller.configureConnection(
          app.copyWith(
            gotify: app.gotify.copyWith(serverUrl: 'https://new.invalid'),
          ),
        );
        expect(platform.stops, 1);
        expect(controller.state.config!.enabled, isFalse);
        expect(platform.saved!.gotify.serverUrl, 'https://new.invalid');
        expect(platform.saved!.gotify.targetDeviceIds, ['phone']);
        await controller.configureConnection(
          app.copyWith(
            gotify: app.gotify.copyWith(targetDeviceIds: ['other-phone']),
          ),
        );
        expect(platform.stops, 2);
        expect(platform.saved!.gotify.targetDeviceIds, ['other-phone']);
      } finally {
        controller.dispose();
        await platform.stream.close();
      }
    },
  );

  testWidgets('Windows can turn sync off while its engine is starting', (
    tester,
  ) async {
    final platform = _Platform(), app = _app();
    final gate = Completer<void>();
    late _Engine engine;
    final controller = ClipboardSyncController(
      platform,
      android: false,
      desktopEngineBuilder: (config, onStatus) =>
          engine = _Engine(config, onStatus)..startGate = gate,
    );
    await controller.configureConnection(app);
    final container = ProviderContainer(
      overrides: [
        clipboardSyncProvider.overrideWith((ref) => controller),
        gotifyProvider.overrideWith((ref) => _Gotify()),
      ],
    );
    try {
      await tester.pumpWidget(_screen(container));
      await tester.tap(find.byKey(const ValueKey('clipboard-sync-switch')));
      await tester.pump();
      final toggle = tester.widget<SwitchListTile>(
        find.byKey(const ValueKey('clipboard-sync-switch')),
      );
      expect(toggle.value, isTrue);
      expect(toggle.onChanged, isNotNull);
      expect(controller.state.busy, isTrue);
      await tester.tap(find.byKey(const ValueKey('clipboard-sync-switch')));
      await tester.pump();
      expect(engine.stops, 1);
      gate.complete();
      await tester.pumpAndSettle();
      expect(controller.state.config!.enabled, isFalse);
      expect(platform.saved!.enabled, isFalse);
    } finally {
      if (!gate.isCompleted) gate.complete();
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await platform.stream.close();
    }
  });

  testWidgets(
    'Windows pause keeps the switch on and explains Gotify settings',
    (tester) async {
      final platform = _Platform(), app = _app();
      platform.saved = ClipboardSyncConfig(
        gotify: app.gotify,
        name: app.localName,
        enabled: true,
      );
      final controller = ClipboardSyncController(platform, android: false);
      await controller.configureConnection(
        app.copyWith(gotify: app.gotify.copyWith(enabled: false)),
      );
      final container = ProviderContainer(
        overrides: [
          clipboardSyncProvider.overrideWith((ref) => controller),
          gotifyProvider.overrideWith((ref) => _Gotify()),
        ],
      );
      try {
        await tester.pumpWidget(_screen(container));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<SwitchListTile>(
                find.byKey(const ValueKey('clipboard-sync-switch')),
              )
              .value,
          isTrue,
        );
        expect(find.textContaining('Sync is paused'), findsWidgets);
        expect(find.textContaining('device is locked'), findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await platform.stream.close();
      }
    },
  );

  testWidgets(
    'simple switch uses Gotify targets; no pairing key or peer setup is shown',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 850));
      final platform = _Platform(), app = _app();
      final controller = ClipboardSyncController(platform, android: true);
      await controller.configureConnection(app);
      final container = ProviderContainer(
        overrides: [
          clipboardSyncProvider.overrideWith((ref) => controller),
          gotifyProvider.overrideWith((ref) => _Gotify()),
        ],
      );
      try {
        await tester.pumpWidget(_screen(container));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('clipboard-sync-switch')),
          findsOneWidget,
        );
        expect(find.text('phone'), findsNWidgets(2));
        expect(find.byKey(const ValueKey('clipboard-sync-key')), findsNothing);
        expect(find.byKey(const ValueKey('clipboard-sync-peer')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('clipboard-sync-switch')));
        await tester.pumpAndSettle();
        expect(platform.starts, 1);
        expect(controller.state.config!.enabled, isTrue);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await platform.stream.close();
        await tester.binding.setSurfaceSize(null);
      }
    },
  );
}
