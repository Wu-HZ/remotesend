import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/services/windows_update_manifest.dart';
import 'package:remote_send/services/windows_update_service.dart';

void main() {
  late Directory root;
  late KeyPair keys;
  late String pub;
  final url = Uri.parse(windowsUpdateManifestUrls.first);

  setUp(() async {
    root = await Directory.systemTemp.createTemp('remotesend-updater-test-');
    keys = await Ed25519().newKeyPairFromSeed(
      Uint8List.fromList(List.filled(32, 3)),
    );
    pub = base64Encode(
      ((await keys.extractPublicKey()) as SimplePublicKey).bytes,
    );
  });
  tearDown(() async => root.delete(recursive: true));

  Future<String> signedBody(List<int> archive) async {
    final digest = sha256.convert(archive).toString();
    final signature = await Ed25519().sign(
      WindowsUpdateManifest.signedMessage(
        version: '1.2.0.7',
        sha256: digest,
        size: archive.length,
        notes: 'test',
      ),
      keyPair: keys,
    );
    return jsonEncode({
      'schemaVersion': 1,
      'appId': windowsUpdateAppId,
      'platform': 'windows',
      'version': '1.2.0.7',
      'url': windowsUpdateZipName,
      'sha256': digest,
      'size': archive.length,
      'notes': 'test',
      'signature': base64Encode(signature.bytes),
    });
  }

  test(
    'checks Tailnet first and falls back only on connection/HTTP failures',
    () async {
      final seen = <Uri>[];
      final body = await signedBody([1, 2, 3]);
      final service = WindowsUpdateService(
        publicKeyBase64: pub,
        cacheDirectory: () async => root,
        readText: (uri) async {
          seen.add(uri);
          if (seen.length == 1) throw const WindowsUpdateException('HTTP 404');
          return body;
        },
      );
      expect((await service.check()).version, '1.2.0.7');
      expect(seen.map((uri) => uri.toString()), windowsUpdateManifestUrls);
    },
  );

  test('bad signature never tries the second host', () async {
    var requests = 0;
    final service = WindowsUpdateService(
      publicKeyBase64: pub,
      cacheDirectory: () async => root,
      readText: (_) async {
        requests++;
        return (await signedBody([1, 2, 3])).replaceFirst('1.2.0.7', '9.9.9.9');
      },
    );
    await expectLater(service.check(), throwsFormatException);
    expect(requests, 1);
  });

  test('bad ZIP bytes leave no ready package and clean .part', () async {
    final body = await signedBody([1, 2, 3]);
    final service = WindowsUpdateService(
      publicKeyBase64: pub,
      cacheDirectory: () async => root,
      readText: (_) async => body,
      streamDownload: (_, part, __, onBytes) async {
        await part.writeAsBytes([1, 2, 4]);
        onBytes(3);
      },
    );
    final manifest = await service.check();
    await expectLater(
      service.download(manifest),
      throwsA(isA<WindowsUpdateException>()),
    );
    expect(root.listSync().whereType<File>().toList(), isEmpty);
  });

  test(
    'valid ZIP cache is reused without network or partial leftovers',
    () async {
      final bytes = [1, 2, 3, 4];
      var requests = 0;
      final service = WindowsUpdateService(
        publicKeyBase64: pub,
        cacheDirectory: () async => root,
        readText: (_) => signedBody(bytes),
        streamDownload: (_, part, maxSize, onBytes) async {
          requests++;
          expect(maxSize, bytes.length);
          await part.writeAsBytes(bytes);
          onBytes(bytes.length);
        },
      );
      final manifest = await service.check();
      final first = await service.download(manifest);
      expect(await first.readAsBytes(), bytes);
      expect((await service.download(manifest)).path, first.path);
      expect(requests, 1);
    },
  );

  test(
    'custom source must be HTTPS with the application-specific path',
    () async {
      final service = WindowsUpdateService(
        publicKeyBase64: pub,
        readText: (_) async => fail('should not request an invalid URL'),
      );
      for (final candidate in [
        'http://example.com/updates/remotesend/app-update.json',
        'https://example.com/updates/other/app-update.json',
        'https://user:password@example.com/updates/remotesend/app-update.json',
      ]) {
        await expectLater(
          service.check(manifestUrl: candidate),
          throwsA(isA<WindowsUpdateException>()),
        );
      }
      expect(url.scheme, 'https');
    },
  );
}
