import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Public key for RemoteSend Windows releases. The signing key lives outside
/// the repository and must never be distributed with an application package.
const windowsUpdatePublicKeyBase64 =
    'Pfej9yq6vBwcRD4MPNsjxMyjHGCXMMTdnPwQJLQbN0I=';

const windowsUpdateAppId = 'remotesend';
const windowsUpdateZipName = 'remote_send.zip';

class WindowsUpdateManifest {
  const WindowsUpdateManifest({
    required this.version,
    required this.uri,
    required this.sha256,
    required this.size,
    required this.notes,
  });

  final String version;
  final Uri uri;
  final String sha256;
  final int size;
  final String notes;

  static List<int> versionSegments(String version) {
    if (!RegExp(r'^\d+\.\d+\.\d+(?:\.\d+)?$').hasMatch(version)) {
      throw const FormatException('Invalid Windows version');
    }
    return version.split('.').map(int.parse).toList();
  }

  static String currentVersion(String name, String buildNumber) {
    final parts = versionSegments(name);
    if (parts.length != 3 || !RegExp(r'^\d+$').hasMatch(buildNumber)) {
      throw const FormatException('Invalid installed version');
    }
    return '$name.$buildNumber';
  }

  static int compareVersions(String a, String b) {
    final left = versionSegments(a);
    final right = versionSegments(b);
    for (var i = 0; i < 4; i++) {
      final value = (i < left.length ? left[i] : 0).compareTo(
        i < right.length ? right[i] : 0,
      );
      if (value != 0) return value;
    }
    return 0;
  }

  /// Fixed-field, length-safe message signed by the publisher. The notes are
  /// base64-encoded so quotes/newlines cannot change field boundaries.
  static Uint8List signedMessage({
    required String version,
    required String sha256,
    required int size,
    required String notes,
  }) => Uint8List.fromList(
    utf8.encode(
      'RemoteSend-Windows-update-v1\n'
      '$windowsUpdateAppId\nwindows\n$version\n'
      '$windowsUpdateZipName\n${sha256.toLowerCase()}\n$size\n'
      '${base64.encode(utf8.encode(notes))}\n',
    ),
  );

  static Future<WindowsUpdateManifest> parseAndVerify(
    String body,
    Uri manifestUrl, {
    String publicKeyBase64 = windowsUpdatePublicKeyBase64,
  }) async {
    if (manifestUrl.scheme != 'https' ||
        manifestUrl.userInfo.isNotEmpty ||
        manifestUrl.hasQuery ||
        manifestUrl.hasFragment) {
      throw const FormatException('Invalid update manifest URL');
    }
    if (utf8.encode(body).length > 64 * 1024) {
      throw const FormatException('Update manifest exceeds 64 KB');
    }
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic> ||
        decoded['schemaVersion'] != 1 ||
        decoded['appId'] != windowsUpdateAppId ||
        decoded['platform'] != 'windows') {
      throw const FormatException('Wrong update manifest identity');
    }
    final version = decoded['version'];
    final url = decoded['url'];
    final sha = decoded['sha256'];
    final size = decoded['size'];
    final notes = decoded['notes'] ?? '';
    final signatureText = decoded['signature'];
    if (version is! String ||
        url != windowsUpdateZipName ||
        sha is! String ||
        size is! int ||
        notes is! String ||
        signatureText is! String ||
        notes.length > 2000 ||
        !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(sha) ||
        size <= 0 ||
        size > 1024 * 1024 * 1024) {
      throw const FormatException('Invalid Windows update fields');
    }
    versionSegments(version);
    Uint8List signatureBytes;
    Uint8List publicKeyBytes;
    try {
      signatureBytes = base64Decode(signatureText);
      publicKeyBytes = base64Decode(publicKeyBase64);
    } on FormatException {
      throw const FormatException('Invalid update signature encoding');
    }
    if (signatureBytes.length != 64 || publicKeyBytes.length != 32) {
      throw const FormatException('Invalid update signature length');
    }
    final message = signedMessage(
      version: version,
      sha256: sha,
      size: size,
      notes: notes,
    );
    final verified = await Ed25519().verify(
      message,
      signature: Signature(
        signatureBytes,
        publicKey: SimplePublicKey(publicKeyBytes, type: KeyPairType.ed25519),
      ),
    );
    if (!verified) {
      throw const FormatException('Update signature verification failed');
    }
    return WindowsUpdateManifest(
      version: version,
      uri: manifestUrl.resolve(windowsUpdateZipName),
      sha256: sha.toLowerCase(),
      size: size,
      notes: notes,
    );
  }
}
