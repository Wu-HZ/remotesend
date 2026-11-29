import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/services/windows_update_manifest.dart';

void main() {
  final manifestUrl = Uri.parse(
    'https://lizhien.tail3fef83.ts.net:8443/updates/remotesend/app-update.json',
  );
  late KeyPair keyPair;
  late String publicKey;

  setUp(() async {
    keyPair = await Ed25519().newKeyPairFromSeed(
      Uint8List.fromList(List.filled(32, 7)),
    );
    publicKey = base64Encode(
      ((await keyPair.extractPublicKey()) as SimplePublicKey).bytes,
    );
  });

  Future<Map<String, dynamic>> signedManifest({
    String notes = '修复「文件」\n比例',
  }) async {
    const version = '1.2.0.7';
    final sha = 'a' * 64;
    const size = 12345;
    final signature = await Ed25519().sign(
      WindowsUpdateManifest.signedMessage(
        version: version,
        sha256: sha,
        size: size,
        notes: notes,
      ),
      keyPair: keyPair,
    );
    return {
      'schemaVersion': 1,
      'appId': windowsUpdateAppId,
      'platform': 'windows',
      'version': version,
      'url': windowsUpdateZipName,
      'sha256': sha,
      'size': size,
      'notes': notes,
      'signature': base64Encode(signature.bytes),
      'futureField': 'ignored',
    };
  }

  test(
    'publisher fixture verifies against the embedded production public key',
    () async {
      final body = await File(
        'test/fixtures/windows_update_signed_manifest.json',
      ).readAsString();
      final manifest = await WindowsUpdateManifest.parseAndVerify(
        body,
        manifestUrl,
      );
      expect(manifest.version, '1.2.0.6');
      expect(manifest.notes, '签名发布测试');
    },
  );

  test(
    'numeric versions include the Flutter build number and never downgrade',
    () {
      expect(WindowsUpdateManifest.currentVersion('1.2.0', '6'), '1.2.0.6');
      expect(WindowsUpdateManifest.compareVersions('1.2.0.7', '1.2.0.6'), 1);
      expect(WindowsUpdateManifest.compareVersions('1.10.0', '1.9.99.99'), 1);
      expect(WindowsUpdateManifest.compareVersions('1.2.0', '1.2.0.0'), 0);
      expect(
        () => WindowsUpdateManifest.versionSegments('1.2.0+7'),
        throwsFormatException,
      );
    },
  );

  test(
    'valid signed manifest resolves ZIP relative to the manifest directory',
    () async {
      final result = await WindowsUpdateManifest.parseAndVerify(
        jsonEncode(await signedManifest()),
        manifestUrl,
        publicKeyBase64: publicKey,
      );
      expect(result.version, '1.2.0.7');
      expect(
        result.uri.toString(),
        'https://lizhien.tail3fef83.ts.net:8443/updates/remotesend/remote_send.zip',
      );
    },
  );

  test('forged version, ZIP hash, notes and signature are rejected', () async {
    final original = await signedManifest();
    for (final changed in [
      {...original, 'version': '9.0.0.0'},
      {...original, 'sha256': 'b' * 64},
      {...original, 'notes': 'new malicious content'},
      {...original, 'signature': base64Encode(List<int>.filled(64, 0))},
    ]) {
      await expectLater(
        WindowsUpdateManifest.parseAndVerify(
          jsonEncode(changed),
          manifestUrl,
          publicKeyBase64: publicKey,
        ),
        throwsFormatException,
      );
    }
  });

  test(
    'rejects wrong app/platform, unsafe ZIP URL and unsupported schemas',
    () async {
      final original = await signedManifest();
      for (final changed in [
        {...original, 'appId': 'other'},
        {...original, 'platform': 'android'},
        {...original, 'schemaVersion': 2},
        {...original, 'url': '../other.zip'},
        {...original, 'url': 'https://evil.example/remote_send.zip'},
      ]) {
        await expectLater(
          WindowsUpdateManifest.parseAndVerify(
            jsonEncode(changed),
            manifestUrl,
            publicKeyBase64: publicKey,
          ),
          throwsFormatException,
        );
      }
    },
  );
}
