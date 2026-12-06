import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:remote_send/models/app_config.dart';
import 'package:remote_send/providers/config_provider.dart';
import 'package:remote_send/services/config_service.dart';

class _Portable extends ConfigService {
  _Portable(this.path);
  final String path;
  @override
  String get portableConfigPath => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'serialized portable saves atomically retain the latest valid JSON and restart state',
    () async {
      SharedPreferences.setMockInitialValues({});
      final dir = await Directory.systemTemp.createTemp('rs_config_atomic_');
      addTearDown(() => dir.delete(recursive: true));
      final store = _Portable('${dir.path}/config.json');
      final n = ConfigNotifier(store);
      addTearDown(n.dispose);
      await n.initialize();
      final initial = n.state.requireValue;
      final saves = [
        for (var i = 0; i < 20; i++)
          n.updateConfig(initial.copyWith(localName: 'name-$i')),
      ];
      expect((await Future.wait(saves)).every((ok) => ok), true);
      final persisted = AppConfig.fromJsonString(
        await File(store.portableConfigPath).readAsString(),
      );
      expect(persisted.localName, 'name-19');
      expect(n.state.requireValue.localName, persisted.localName);
      expect(
        await dir.list().where((e) => e.path.endsWith('.tmp')).isEmpty,
        true,
      );
      final restart = ConfigNotifier(_Portable(store.portableConfigPath));
      addTearDown(restart.dispose);
      await restart.initialize();
      expect(restart.state.requireValue.localName, 'name-19');
    },
  );
  test(
    'latest non-portable save removes stale portable precedence and survives with no servers',
    () async {
      SharedPreferences.setMockInitialValues({});
      final dir = await Directory.systemTemp.createTemp('rs_config_mode_');
      addTearDown(() => dir.delete(recursive: true));
      final store = _Portable('${dir.path}/config.json');
      await store.initialize();
      expect(
        await store.saveConfig(
          AppConfig(portableMode: true, localName: 'old portable'),
        ),
        true,
      );
      expect(
        await store.saveConfig(
          AppConfig(
            portableMode: false,
            localName: 'latest preferences',
            themeMode: 'dark',
          ),
        ),
        true,
      );
      expect(File(store.portableConfigPath).existsSync(), false);
      final restart = _Portable(store.portableConfigPath);
      await restart.initialize();
      final loaded = await restart.loadConfig();
      expect(loaded.localName, 'latest preferences');
      expect(loaded.themeMode, 'dark');
      expect(loaded.portableMode, false);
      expect(loaded.servers, isEmpty);
    },
  );
  test(
    'failed portable atomic replacement does not remove the existing target',
    () async {
      SharedPreferences.setMockInitialValues({});
      final dir = await Directory.systemTemp.createTemp('rs_config_failure_');
      addTearDown(() => dir.delete(recursive: true));
      final target = Directory('${dir.path}/config.json');
      await target.create();
      await File('${target.path}/preserved.txt').writeAsString('keep');
      final store = _Portable(target.path);
      await store.initialize();
      expect(await store.saveConfig(AppConfig(portableMode: true)), false);
      expect(await File('${target.path}/preserved.txt').readAsString(), 'keep');
      expect(
        await dir.list().where((e) => e.path.endsWith('.tmp')).isEmpty,
        true,
      );
    },
  );
}
