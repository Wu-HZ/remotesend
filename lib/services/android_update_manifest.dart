import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'windows_update_manifest.dart' show windowsUpdatePublicKeyBase64;

const androidUpdatePublicKeyBase64 = windowsUpdatePublicKeyBase64;
const androidUpdatePackageName = 'com.remotesend.remote_send';
const androidUpdateApkName = 'remote_send.apk';

/// Signed, platform-separated update metadata. This is not a WebDAV listing.
class AndroidUpdateManifest {
  const AndroidUpdateManifest({
    required this.version,
    required this.versionCode,
    required this.uri,
    required this.sha256,
    required this.size,
    required this.notes,
  });

  final String version;
  final int versionCode;
  final Uri uri;
  final String sha256;
  final int size;
  final String notes;

  static Uint8List signedMessage({
    required String version,
    required int versionCode,
    required String sha256,
    required int size,
    required String notes,
  }) => Uint8List.fromList(
    utf8.encode(
      'RemoteSend-Android-update-v1\n'
      'remotesend\nandroid\n$version\n'
      '$androidUpdatePackageName\n$versionCode\n$androidUpdateApkName\n'
      '${sha256.toLowerCase()}\n$size\n'
      '${base64Encode(utf8.encode(notes))}\n',
    ),
  );

  static Future<AndroidUpdateManifest> parseAndVerify(
    String body,
    Uri manifestUrl, {
    String publicKeyBase64 = androidUpdatePublicKeyBase64,
  }) async {
    if (manifestUrl.scheme != 'https' ||
        manifestUrl.userInfo.isNotEmpty ||
        manifestUrl.hasQuery ||
        manifestUrl.hasFragment ||
        !manifestUrl.path.endsWith(
          '/updates/remotesend/android/app-update.json',
        )) {
      throw const FormatException('Invalid Android update manifest URL');
    }
    if (utf8.encode(body).length > 64 * 1024) {
      throw const FormatException('Update manifest exceeds 64 KB');
    }
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic> ||
        decoded['schemaVersion'] != 1 ||
        decoded['appId'] != 'remotesend' ||
        decoded['platform'] != 'android' ||
        decoded['packageName'] != androidUpdatePackageName) {
      throw const FormatException('Wrong Android update identity');
    }
    final version = decoded['version'];
    final code = decoded['versionCode'];
    final sha = decoded['sha256'];
    final size = decoded['size'];
    final notes = decoded['notes'] ?? '';
    final signatureText = decoded['signature'];
    if (version is! String ||
        !RegExp(r'^\d+\.\d+\.\d+\.\d+$').hasMatch(version) ||
        code is! int ||
        code <= 0 ||
        code > 2147483647 ||
        int.tryParse(version.split('.').last) != code ||
        decoded['url'] != androidUpdateApkName ||
        sha is! String ||
        !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(sha) ||
        size is! int ||
        size <= 0 ||
        size > 1024 * 1024 * 1024 ||
        notes is! String ||
        notes.length > 2000 ||
        signatureText is! String) {
      throw const FormatException('Invalid Android update fields');
    }
    late final List<int> signature;
    late final List<int> publicKey;
    try {
      signature = base64Decode(signatureText);
      publicKey = base64Decode(publicKeyBase64);
    } on FormatException {
      throw const FormatException('Invalid update signature encoding');
    }
    if (signature.length != 64 || publicKey.length != 32) {
      throw const FormatException('Invalid update signature length');
    }
    if (!await Ed25519().verify(
      signedMessage(
        version: version,
        versionCode: code,
        sha256: sha,
        size: size,
        notes: notes,
      ),
      signature: Signature(
        signature,
        publicKey: SimplePublicKey(publicKey, type: KeyPairType.ed25519),
      ),
    )) {
      throw const FormatException('Update signature verification failed');
    }
    return AndroidUpdateManifest(
      version: version,
      versionCode: code,
      uri: manifestUrl.resolve(androidUpdateApkName),
      sha256: sha.toLowerCase(),
      size: size,
      notes: notes,
    );
  }
}
