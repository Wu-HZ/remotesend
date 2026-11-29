import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/services/windows_update_installer.dart';
import 'package:remote_send/services/windows_update_manifest.dart';
import 'package:remote_send/services/windows_update_service.dart';

void main() {
  late Directory root;
  setUp(
    () async =>
        root = await Directory.systemTemp.createTemp('update-stage-test-'),
  );
  tearDown(() async => root.delete(recursive: true));

  Future<(File, WindowsUpdateManifest)> buildZip({String? extraPath}) async {
    final archive = Archive();
    for (final name in [
      'remote_send.exe',
      'flutter_windows.dll',
      'data/app.so',
      'data/icudtl.dat',
      'data/flutter_assets/AssetManifest.bin',
      if (extraPath != null) extraPath,
    ]) {
      archive.addFile(ArchiveFile(name, 2, [1, 2]));
    }
    final package = File('${root.path}${Platform.pathSeparator}test.zip');
    await package.writeAsBytes(ZipEncoder().encode(archive));
    final bytes = await package.readAsBytes();
    return (
      package,
      WindowsUpdateManifest(
        version: '1.2.0.7',
        uri: Uri.parse(
          'https://example.com/updates/remotesend/remote_send.zip',
        ),
        sha256: sha256.convert(bytes).toString(),
        size: bytes.length,
        notes: 'test',
      ),
    );
  }

  test(
    'stage extracts only signed program files and never user data',
    () async {
      final (package, manifest) = await buildZip();
      final stage = await const WindowsUpdateInstaller().prepare(
        package,
        manifest,
        tempRoot: root,
      );
      expect(stage.files, contains('remote_send.exe'));
      expect(
        await File(
          '${stage.appDirectory.path}${Platform.pathSeparator}remote_send.exe',
        ).readAsBytes(),
        [1, 2],
      );
      expect(stage.files, isNot(contains('config.json')));
    },
  );

  test(
    'rejects traversal, configuration, Downloads and unexpected root files',
    () async {
      for (final bad in [
        '../config.json',
        'config.json',
        'window_state.json',
        'Downloads/personal.txt',
        'data/../../other.txt',
        'unrecognized.exe',
        'data/CON.txt',
        'data/evil:stream',
      ]) {
        final (package, manifest) = await buildZip(extraPath: bad);
        await expectLater(
          const WindowsUpdateInstaller().prepare(
            package,
            manifest,
            tempRoot: root,
          ),
          throwsA(isA<WindowsUpdateException>()),
        );
      }
    },
  );

  test('preflights install directory before closing the application', () async {
    final target = Directory('${root.path}${Platform.pathSeparator}installed');
    await target.create();
    const installer = WindowsUpdateInstaller();
    await installer.ensureWritableInstallDirectory(target.path, 12345);
    expect(
      target.listSync().where(
        (entry) => entry.path.contains('.remotesend-update-write-'),
      ),
      isEmpty,
    );
    await expectLater(
      installer.ensureWritableInstallDirectory(
        '${root.path}${Platform.pathSeparator}missing',
        12345,
      ),
      throwsA(isA<WindowsUpdateException>()),
    );
  });

  test(
    'does not extract a tampered ZIP even if the ZIP is structurally valid',
    () async {
      final (package, manifest) = await buildZip();
      await package.writeAsBytes([1, 2, 3]);
      await expectLater(
        const WindowsUpdateInstaller().prepare(
          package,
          manifest,
          tempRoot: root,
        ),
        throwsA(isA<WindowsUpdateException>()),
      );
    },
  );
}
