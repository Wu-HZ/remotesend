// Complete production RemoteSend UI/updater, with storage isolation only.
// This entrypoint must never be signed or shipped as a normal app.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';
import 'package:remote_send/main.dart' as production;
import 'package:remote_send/models/app_config.dart';
import 'package:remote_send/models/clipboard_sync.dart';
import 'package:remote_send/models/gotify_models.dart';
import 'package:remote_send/models/root_clipboard.dart';
import 'package:remote_send/providers/config_provider.dart';
import 'package:remote_send/services/clipboard_sync_engine.dart';
import 'package:remote_send/providers/clipboard_sync_provider.dart';
import 'package:remote_send/providers/app_visibility_provider.dart';
import 'package:remote_send/providers/windows_update_provider.dart';
import 'package:remote_send/services/clipboard_sync_platform.dart';
import 'package:remote_send/services/window_service.dart';
import 'package:remote_send/services/windows_update_service.dart';
import 'package:remote_send/services/windows_update_manifest.dart';
import 'package:remote_send/screens/home_screen.dart';
import 'package:remote_send/widgets/windows_update_prompt.dart';

Object? _semanticsHandle;

class _IsolatedRoute extends HttpOverrides {
  _IsolatedRoute(this.proxy);
  final String proxy;
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..findProxy = (uri) => uri.host == '127.0.0.1' ? 'DIRECT' : proxy;
}

class _IsolatedUpdateService extends WindowsUpdateService {
  _IsolatedUpdateService({
    required this.source,
    required super.cacheDirectory,
    required super.publicKeyBase64,
  });
  final String source;
  @override
  Future<WindowsUpdateManifest> check({String? manifestUrl}) =>
      super.check(manifestUrl: source);
}

class _IsolatedVault extends ClipboardSyncPlatform {
  _IsolatedVault(this.value);
  ClipboardSyncConfig? value;
  @override
  Future<ClipboardSyncConfig?> load() async => value;
  @override
  Future<void> save(ClipboardSyncConfig config) async {
    value = config;
  }
}

class _IsolatedClipboard implements SyncClipboard {
  @override
  bool get eventDriven => false;
  @override
  Stream<void> get changes => const Stream.empty();
  @override
  Future<void> start() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<bool> locked() async =>
      await const MethodChannel(
        'remote_send/clipboard_sync',
      ).invokeMethod<bool>('locked') ??
      true;
  @override
  Future<RootClipboardSnapshot> read() async => const RootClipboardSnapshot(
    RootClipboardMetadata(kind: RootClipboardKind.text, bytes: 20),
    'integration baseline',
  );
  @override
  Future<void> write(String text) async {}
  @override
  Future<void> notifyReceived(String name, String text) async {}
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final directory = Directory(p.dirname(Platform.resolvedExecutable));
  final requestFile = File(p.join(directory.path, 'update-e2e.json'));
  if (!await requestFile.exists()) {
    throw StateError(
      'Isolated Windows update integration requires its private profile',
    );
  }
  final request =
      jsonDecode(await requestFile.readAsString()) as Map<String, dynamic>;
  if (request['isolatedTest'] != true ||
      !p.equals(
        p.normalize(request['installDirectory'] as String),
        p.normalize(directory.path),
      )) {
    throw StateError('Invalid isolated update profile');
  }
  final source = Uri.parse(request['manifestUrl'] as String);
  if (source.scheme != 'https' ||
      !source.path.contains('/e2e/') ||
      !source.path.endsWith('/updates/remotesend/app-update.json')) {
    throw StateError(
      'Integration driver only accepts an isolated HTTPS test feed',
    );
  }
  final configFile = File(p.join(directory.path, 'config.json'));
  final fresh = request['freshInstall'] == true;
  if (fresh && await configFile.exists()) {
    throw StateError('Fresh install must not have an existing config');
  }
  // Do not seed the fresh-install config. The production ConfigService must
  // create it from empty preferences, as it does for a genuinely new user.
  final config = fresh
      ? AppConfig(portableMode: true).toJson()
      : jsonDecode(await configFile.readAsString()) as Map<String, dynamic>;
  final gotify = GotifyConfig.fromJson(
    Map<String, dynamic>.from(config['gotify'] as Map),
  );
  if ((!fresh && config['windowsUpdateManifestUrl'] != source.toString()) ||
      config['localUploadApiEnabled'] == true ||
      (gotify.enabled &&
          (Uri.parse(gotify.serverUrl).host != '127.0.0.1' ||
              gotify.appToken != 'e2e-app' ||
              gotify.clientToken != 'e2e-client')) ||
      (config['servers'] as List?)?.isNotEmpty == true) {
    throw StateError(
      'Integration profile must disable unrelated network services',
    );
  }
  final proxy = request['proxy'];
  if (proxy != null) {
    if (proxy is! String ||
        !RegExp(r'^PROXY 127\.0\.0\.1:\d+$').hasMatch(proxy)) {
      throw StateError('Only a loopback test tunnel is permitted');
    }
    HttpOverrides.global = _IsolatedRoute(proxy);
  }
  final cache = Directory(p.join(directory.path, 'private-update-cache'));
  SharedPreferences.setMockInitialValues({});
  await windowManager.ensureInitialized();
  final saved = await WindowService().load();
  await windowManager.waitUntilReadyToShow(
    const WindowOptions(
      size: Size(620, 760),
      minimumSize: Size(420, 630),
      center: true,
    ),
    () async {
      if (saved?.rect != null) await windowManager.setBounds(saved!.rect!);
      await windowManager.show();
      await windowManager.focus();
    },
  );
  await windowManager.setTitle('Isolated Windows update integration');
  // Keep the real Flutter semantics tree available to UI Automation so the
  // harness invokes the actual Install and restart button, never install().
  _semanticsHandle = WidgetsBinding.instance.ensureSemantics();
  final container = ProviderContainer(
    overrides: [
      clipboardSyncProvider.overrideWith((ref) {
        final controller = ClipboardSyncController(
          _IsolatedVault(
            ClipboardSyncConfig(
              gotify: gotify,
              name: config['localName'] as String,
              enabled: gotify.enabled,
            ),
          ),
          android: false,
          desktopEngineBuilder: (config, status) => ClipboardSyncEngine(
            config: config,
            clipboard: _IsolatedClipboard(),
            onStatus: status,
          ),
        );
        ref.listen(configProvider, (_, next) {
          final app = next.valueOrNull;
          if (app != null) unawaited(controller.configureConnection(app));
        }, fireImmediately: true);
        return controller;
      }),
      windowsUpdateServiceProvider.overrideWithValue(
        _IsolatedUpdateService(
          source: source.toString(),
          cacheDirectory: () async => cache,
          publicKeyBase64: request['publicKey'] as String,
        ),
      ),
    ],
  );
  final info = await PackageInfo.fromPlatform();
  final events = File(p.join(directory.path, 'update-e2e-$pid.jsonl'));
  Future<void> writing = Future<void>.value();
  void record(Map<String, Object?> event) {
    final line = jsonEncode({
      'pid': pid,
      'version': '${info.version}.${info.buildNumber}',
      'time': DateTime.now().toIso8601String(),
      ...event,
    });
    writing = writing.then(
      (_) =>
          events.writeAsString('$line\n', mode: FileMode.append, flush: true),
    );
  }

  record({'event': 'started', 'semanticsEnabled': _semanticsHandle != null});
  if (fresh) {
    container.listen(configProvider, (_, state) {
      final app = state.valueOrNull;
      if (app == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        var homeRendered = false;
        void visit(Element element) {
          if (element.widget is HomeScreen) homeRendered = true;
          element.visitChildElements(visit);
        }

        final root = WidgetsBinding.instance.rootElement;
        if (root != null) visit(root);
        record({
          'event': 'fresh-install-ready',
          'homeRendered': homeRendered,
          'configCreated': configFile.existsSync(),
          'serverCount': app.servers.length,
          'gotifyEnabled': app.gotify.enabled,
          'localUploadApiEnabled': app.localUploadApiEnabled,
          'portableMode': app.portableMode,
        });
      });
      WidgetsBinding.instance.scheduleFrame();
    });
  }
  container.listen<ClipboardSyncUiState>(clipboardSyncProvider, (_, state) {
    record({
      'event': 'clipboard-state',
      'enabled': state.config?.enabled,
      'phase': state.status.phase,
      'error': state.error ?? state.status.error,
    });
  }, fireImmediately: true);
  String? previousState;
  container.listen<WindowsUpdateState>(windowsUpdateProvider, (_, state) {
    final identity =
        '${state.phase}:${state.currentVersion}:${state.installResult}:${state.installFailed}';
    if (identity == previousState) return;
    previousState = identity;
    record({
      'event': 'update-state',
      'phase': state.phase.name,
      'currentVersion': state.currentVersion,
      'targetVersion': state.manifest?.version,
      'installFailed': state.installFailed,
      'installResult': state.installResult,
      'message': state.message,
    });
  }, fireImmediately: true);
  // Read the rendered button's bounds only. The external harness sends real
  // pointer messages to this process's Flutter HWND; it never invokes install()
  // or the Dart onPressed callback directly. Windows Flutter currently exposes
  // only FLUTTERVIEW to UIA on this SDK, so UIA alone cannot locate the button.
  Timer.periodic(const Duration(milliseconds: 300), (_) async {
    if (container.read(windowsUpdateProvider).phase !=
        WindowsUpdatePhase.ready) {
      return;
    }
    await windowManager.show();
    unawaited(windowManager.focus());
    // The isolated harness delivers input to this HWND even when another tool
    // console owns OS foreground focus. Emulate the user activating this test
    // window so the production idle/foreground consent gate can render.
    container.read(appForegroundProvider.notifier).state = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      RenderBox? button;
      void searchButton(Element element) {
        if (element.widget is FilledButton) {
          var matches = false;
          void searchText(Element child) {
            if (child.widget is Text &&
                (child.widget as Text).data == 'Install and restart') {
              matches = true;
            }
            child.visitChildElements(searchText);
          }

          element.visitChildElements(searchText);
          final render = element.findRenderObject();
          if (matches && render is RenderBox && render.hasSize) button = render;
        }
        element.visitChildElements(searchButton);
      }

      void searchDialog(Element element) {
        if (element.widget is WindowsUpdatePrompt) {
          searchButton(element);
          return;
        }
        element.visitChildElements(searchDialog);
      }

      final root = WidgetsBinding.instance.rootElement;
      if (root == null) return;
      searchDialog(root);
      final target = button;
      if (target == null) return;
      final center = target.localToGlobal(target.size.center(Offset.zero));
      final dpr = WidgetsBinding
          .instance
          .platformDispatcher
          .views
          .first
          .devicePixelRatio;
      unawaited(
        File(p.join(directory.path, 'update-e2e-button.json')).writeAsString(
          jsonEncode({
            'pid': pid,
            'x': center.dx,
            'y': center.dy,
            'dpr': dpr,
            'label': 'Install and restart',
            'renderedDialog': true,
          }),
          flush: true,
        ),
      );
    });
    WidgetsBinding.instance.scheduleFrame();
  });
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const production.RemoteSendApp(),
    ),
  );
}
