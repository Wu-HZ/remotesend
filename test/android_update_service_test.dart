import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/services/android_update_manifest.dart';
import 'package:remote_send/services/android_update_service.dart';

void main() {
  late Directory root;
  late KeyPair keys;
  late String publicKey;
  setUp(() async {
    root = await Directory.systemTemp.createTemp(
      'android-updater-service-test-',
    );
    keys = await Ed25519().newKeyPairFromSeed(
      Uint8List.fromList(List.filled(32, 8)),
    );
    publicKey = base64Encode(
      ((await keys.extractPublicKey()) as SimplePublicKey).bytes,
    );
  });
  tearDown(() async => root.delete(recursive: true));

  Future<String> signedBody(List<int> apk) async {
    final digest = sha256.convert(apk).toString();
    final signature = await Ed25519().sign(
      AndroidUpdateManifest.signedMessage(
        version: '1.2.0.11',
        versionCode: 11,
        sha256: digest,
        size: apk.length,
        notes: 'test',
      ),
      keyPair: keys,
    );
    return jsonEncode({
      'schemaVersion': 1,
      'appId': 'remotesend',
      'platform': 'android',
      'packageName': androidUpdatePackageName,
      'version': '1.2.0.11',
      'versionCode': 11,
      'url': androidUpdateApkName,
      'sha256': digest,
      'size': apk.length,
      'notes': 'test',
      'signature': base64Encode(signature.bytes),
    });
  }

  test(
    'checks Tailnet first; fallback is only for connection/HTTP failure',
    () async {
      final seen = <Uri>[];
      final body = await signedBody([1, 2, 3]);
      final service = AndroidUpdateService(
        cacheDirectory: () async => root,
        publicKeyBase64: publicKey,
        readText: (uri) async {
          seen.add(uri);
          if (seen.length == 1) throw const AndroidUpdateException('HTTP 404');
          return body;
        },
      );
      expect((await service.check()).versionCode, 11);
      expect(seen.map((uri) => uri.toString()), androidUpdateManifestUrls);
    },
  );

  test('invalid signature does not fall back to another origin', () async {
    var requests = 0;
    final service = AndroidUpdateService(
      publicKeyBase64: publicKey,
      readText: (_) async {
        requests++;
        return (await signedBody([
          1,
          2,
          3,
        ])).replaceFirst('1.2.0.11', '1.2.0.12');
      },
    );
    await expectLater(service.check(), throwsFormatException);
    expect(requests, 1);
  });

  test('wrong APK hash leaves no ready APK or partial file', () async {
    final body = await signedBody([1, 2, 3]);
    final service = AndroidUpdateService(
      publicKeyBase64: publicKey,
      cacheDirectory: () async => root,
      readText: (_) async => body,
      streamDownload: (_, part, __, onBytes) async {
        await part.writeAsBytes([1, 2, 4]);
        onBytes(3);
      },
    );
    await expectLater(
      service.download(await service.check()),
      throwsA(isA<AndroidUpdateException>()),
    );
    expect(root.listSync().whereType<File>().toList(), isEmpty);
  });

  test(
    'cache is reused and corrupt cache forces verified redownload',
    () async {
      final bytes = [1, 2, 3];
      var downloads = 0;
      final service = AndroidUpdateService(
        publicKeyBase64: publicKey,
        cacheDirectory: () async => root,
        readText: (_) => signedBody(bytes),
        streamDownload: (_, part, max, onBytes) async {
          downloads++;
          expect(max, bytes.length);
          await part.writeAsBytes(bytes);
          onBytes(bytes.length);
        },
      );
      final manifest = await service.check();
      final first = await service.download(manifest);
      expect(await first.readAsBytes(), bytes);
      expect((await service.download(manifest)).path, first.path);
      expect(downloads, 1);
      await first.writeAsBytes([1, 2, 4]);
      expect((await service.download(manifest)).path, first.path);
      expect(downloads, 2);
      expect(await first.readAsBytes(), bytes);
    },
  );

  test(
    'custom source must use Android HTTPS feed without credentials',
    () async {
      final service = AndroidUpdateService(
        publicKeyBase64: publicKey,
        readText: (_) async => fail('no request for invalid source'),
      );
      for (final source in [
        'http://example.org/updates/remotesend/android/app-update.json',
        'https://example.org/updates/remotesend/app-update.json',
        'https://a:b@example.org/updates/remotesend/android/app-update.json',
        'https://example.org/updates/remotesend/android/app-update.json?token=1',
      ]) {
        await expectLater(
          service.check(manifestUrl: source),
          throwsA(isA<AndroidUpdateException>()),
        );
      }
    },
  );
}
