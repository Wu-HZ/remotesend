import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/models/app_config.dart';
import 'package:remote_send/models/clipboard_sync.dart';
import 'package:remote_send/models/gotify_models.dart';
import 'package:remote_send/providers/clipboard_sync_provider.dart';
import 'package:remote_send/services/clipboard_sync_platform.dart';

class _Platform extends ClipboardSyncPlatform {
  _Platform(this.saved);
  ClipboardSyncConfig saved;
  int starts = 0, stops = 0;
  Completer<ClipboardSyncConfig?>? renameGate;
  final events = StreamController<ClipboardSyncStatus>.broadcast(sync: true);
  @override
  Future<ClipboardSyncConfig?> load() async => saved;
  @override
  Future<void> save(ClipboardSyncConfig cfg) async {
    saved = cfg;
  }

  @override
  Future<ClipboardSyncStatus> status() async =>
      const ClipboardSyncStatus(phase: 'running');
  @override
  Stream<ClipboardSyncStatus> get statuses => events.stream;
  @override
  Future<void> startAndroid() async {
    starts++;
  }

  @override
  Future<void> stopAndroid() async {
    stops++;
    saved = saved.copyWith(enabled: false);
  }

  @override
  Future<ClipboardSyncConfig?> renameAndroid(String name) async =>
      renameGate == null
      ? (saved = saved.copyWith(name: name))
      : renameGate!.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final gotify = GotifyConfig(
    enabled: true,
    serverUrl: 'https://synthetic.invalid',
    appToken: 'synthetic',
    clientToken: 'synthetic',
    deviceId: 'self',
    targetDeviceIds: ['a', 'b'],
  );
  for (final nativeStop in [false, true]) {
    test(
      'late rename cannot undo ${nativeStop ? 'notification' : 'UI'} Stop',
      () async {
        final app = AppConfig(localName: 'old', gotify: gotify);
        final platform = _Platform(
          ClipboardSyncConfig(gotify: gotify, name: 'old', enabled: true),
        );
        final n = ClipboardSyncController(platform, android: true);
        addTearDown(n.dispose);
        addTearDown(platform.events.close);
        await n.configureConnection(app);
        platform.renameGate = Completer();
        final rename = n.configureConnection(app.copyWith(localName: 'new'));
        final obsolete = platform.saved.copyWith(name: 'new');
        if (nativeStop) {
          platform.saved = platform.saved.copyWith(enabled: false);
          platform.events.add(const ClipboardSyncStatus());
          await Future<void>.delayed(Duration.zero);
        } else {
          await n.stop();
        }
        platform.renameGate!.complete(obsolete);
        await rename;
        expect(n.state.config!.enabled, false);
        expect(platform.saved.enabled, false);
        expect(platform.starts, 0);
      },
    );
  }
  test('Android identity changes still require explicit re-enable', () async {
    final app = AppConfig(localName: 'old', gotify: gotify);
    final platform = _Platform(
      ClipboardSyncConfig(gotify: gotify, name: 'old', enabled: true),
    );
    final n = ClipboardSyncController(platform, android: true);
    addTearDown(n.dispose);
    addTearDown(platform.events.close);
    await n.configureConnection(app);
    await n.configureConnection(
      app.copyWith(gotify: gotify.copyWith(appToken: 'different')),
    );
    expect(n.state.config!.enabled, false);
    expect(platform.stops, 1);
    expect(platform.starts, 0);
  });
  test(
    'platform rename sends only name and honors native disabled result',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(ClipboardSyncPlatform.methods, (
        call,
      ) async {
        expect(call.method, 'rename');
        expect(call.arguments, {'name': 'new'});
        return '{"version":2,"name":"new","enabled":false,"gotify":{}}';
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(
          ClipboardSyncPlatform.methods,
          null,
        ),
      );
      final result = await const ClipboardSyncPlatform().renameAndroid('new');
      expect(result!.enabled, false);
      expect(result.name, 'new');
    },
  );
}
