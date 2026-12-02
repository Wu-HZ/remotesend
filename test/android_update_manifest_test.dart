import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/services/android_update_manifest.dart';
import 'package:remote_send/services/android_update_service.dart';

void main() {
  late KeyPair keys;
  late String publicKey;
  final uri = Uri.parse(androidUpdateManifestUrls.first);
  setUp(() async {
    keys = await Ed25519().newKeyPairFromSeed(
      Uint8List.fromList(List.filled(32, 7)),
    );
    publicKey = base64Encode(
      ((await keys.extractPublicKey()) as SimplePublicKey).bytes,
    );
  });

  Future<Map<String, Object>> signed({
    String version = '1.2.0.11',
    int code = 11,
  }) async {
    const notes = 'Android: verified in-app update';
    final sha = sha256.convert([1, 2, 3]).toString();
    final signature = await Ed25519().sign(
      AndroidUpdateManifest.signedMessage(
        version: version,
        versionCode: code,
        sha256: sha,
        size: 3,
        notes: notes,
      ),
      keyPair: keys,
    );
    return {
      'schemaVersion': 1,
      'appId': 'remotesend',
      'platform': 'android',
      'packageName': androidUpdatePackageName,
      'version': version,
      'versionCode': code,
      'url': androidUpdateApkName,
      'sha256': sha,
      'size': 3,
      'notes': notes,
      'signature': base64Encode(signature.bytes),
    };
  }

  test(
    'valid signed Android APK manifest resolves only the same directory',
    () async {
      final m = await AndroidUpdateManifest.parseAndVerify(
        jsonEncode(await signed()),
        uri,
        publicKeyBase64: publicKey,
      );
      expect(m.uri.toString(), uri.resolve('remote_send.apk').toString());
      expect(m.version, '1.2.0.11');
      expect(m.versionCode, 11);
      expect(m.size, 3);
    },
  );

  test('cannot reuse Windows signatures, feed, package or APK path', () async {
    final original = await signed();
    for (final changes in [
      {'platform': 'windows'},
      {'packageName': 'attacker.app'},
      {'url': '../remote_send.apk'},
      {'url': 'https://evil.example/remote_send.apk'},
      {'versionCode': 12},
      {'version': '1.2.0.12'},
    ]) {
      await expectLater(
        AndroidUpdateManifest.parseAndVerify(
          jsonEncode({...original, ...changes}),
          uri,
          publicKeyBase64: publicKey,
        ),
        throwsFormatException,
      );
    }
    await expectLater(
      AndroidUpdateManifest.parseAndVerify(
        jsonEncode(original),
        Uri.parse('https://example.org/updates/remotesend/app-update.json'),
        publicKeyBase64: publicKey,
      ),
      throwsFormatException,
    );
  });

  test('tampering with notes, digest, size or signature fails', () async {
    final original = await signed();
    for (final changes in [
      {'notes': 'forged'},
      {'sha256': 'f' * 64},
      {'size': 4},
      {'signature': base64Encode(List.filled(64, 0))},
    ]) {
      await expectLater(
        AndroidUpdateManifest.parseAndVerify(
          jsonEncode({...original, ...changes}),
          uri,
          publicKeyBase64: publicKey,
        ),
        throwsFormatException,
      );
    }
  });

  test(
    'rejects manifest size limit, credentials, query and malformed fields',
    () async {
      final original = await signed();
      await expectLater(
        AndroidUpdateManifest.parseAndVerify(
          jsonEncode({...original, 'notes': 'a' * 66000}),
          uri,
          publicKeyBase64: publicKey,
        ),
        throwsFormatException,
      );
      for (final badUri in [
        'http://example.com/updates/remotesend/android/app-update.json',
        'https://user:pass@example.com/updates/remotesend/android/app-update.json',
        'https://example.com/updates/remotesend/android/app-update.json?x=1',
      ]) {
        await expectLater(
          AndroidUpdateManifest.parseAndVerify(
            jsonEncode(original),
            Uri.parse(badUri),
            publicKeyBase64: publicKey,
          ),
          throwsFormatException,
        );
      }
      await expectLater(
        AndroidUpdateManifest.parseAndVerify(
          jsonEncode({...original, 'size': -1}),
          uri,
          publicKeyBase64: publicKey,
        ),
        throwsFormatException,
      );
    },
  );
}
