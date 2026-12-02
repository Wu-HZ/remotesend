import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'android_update_manifest.dart';

const androidUpdateManifestUrls = [
  'https://lizhien.tail3fef83.ts.net:8443/updates/remotesend/android/app-update.json',
  'https://172.16.100.250:8443/updates/remotesend/android/app-update.json',
];

class AndroidUpdateException implements Exception {
  const AndroidUpdateException(this.message);
  final String message;
  @override
  String toString() => message;
}

class AndroidUpdateService {
  AndroidUpdateService({
    Future<Directory> Function()? cacheDirectory,
    Future<String> Function(Uri uri)? readText,
    Future<void> Function(
      Uri uri,
      File part,
      int maxSize,
      void Function(int) onBytes,
    )?
    streamDownload,
    this.publicKeyBase64 = androidUpdatePublicKeyBase64,
  }) : _cacheDirectory = cacheDirectory ?? _defaultCacheDirectory,
       _readText = readText,
       _streamDownload = streamDownload;

  final Future<Directory> Function() _cacheDirectory;
  final Future<String> Function(Uri)? _readText;
  final Future<void> Function(Uri, File, int, void Function(int))?
  _streamDownload;
  final String publicKeyBase64;

  Future<Directory> cacheDirectory() => _cacheDirectory();

  static Future<Directory> _defaultCacheDirectory() async {
    final root = await getApplicationSupportDirectory();
    return Directory(p.join(root.path, 'RemoteSend', 'updates', 'android'));
  }

  static HttpClient _client() => HttpClient()
    ..connectionTimeout = const Duration(seconds: 12)
    // Only the two built-in MeshCentral hosts may use their existing private
    // CA. Ed25519 still authenticates the entire update identity and hash.
    ..badCertificateCallback = (_, host, port) =>
        port == 8443 &&
        (host == 'lizhien.tail3fef83.ts.net' || host == '172.16.100.250');

  static Future<HttpClientResponse> _get(HttpClient client, Uri uri) async {
    if (uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const AndroidUpdateException('更新地址必须是无凭据的 HTTPS 地址');
    }
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
    final response = await request.close().timeout(const Duration(seconds: 20));
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw AndroidUpdateException('更新文件返回 HTTP ${response.statusCode}');
    }
    return response;
  }

  static Future<String> _httpText(Uri uri) async {
    final client = _client();
    try {
      final response = await _get(client, uri);
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(const Duration(seconds: 60))) {
        bytes.add(chunk);
        if (bytes.length > 64 * 1024) {
          throw const AndroidUpdateException('更新清单超过 64 KB');
        }
      }
      return utf8.decode(bytes.takeBytes());
    } finally {
      client.close(force: true);
    }
  }

  Future<AndroidUpdateManifest> check({String? manifestUrl}) async {
    final urls = manifestUrl == null || manifestUrl.trim().isEmpty
        ? androidUpdateManifestUrls
        : [manifestUrl.trim()];
    Object? lastConnectionError;
    for (final candidate in urls) {
      final uri = Uri.tryParse(candidate);
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.userInfo.isNotEmpty ||
          uri.hasQuery ||
          uri.hasFragment ||
          !uri.path.endsWith('/updates/remotesend/android/app-update.json')) {
        throw const AndroidUpdateException('Android 更新清单地址无效');
      }
      try {
        final body = await (_readText ?? _httpText)(uri);
        // A forged or malformed manifest must not trigger another origin.
        return await AndroidUpdateManifest.parseAndVerify(
          body,
          uri,
          publicKeyBase64: publicKeyBase64,
        );
      } on FormatException {
        rethrow;
      } on AndroidUpdateException catch (error) {
        lastConnectionError = error;
      } on HttpException catch (error) {
        lastConnectionError = error;
      } on SocketException catch (error) {
        lastConnectionError = error;
      } on HandshakeException catch (error) {
        lastConnectionError = error;
      } on TimeoutException catch (error) {
        lastConnectionError = error;
      }
    }
    throw AndroidUpdateException('无法读取 Android 更新清单：$lastConnectionError');
  }

  static Future<void> _httpDownload(
    Uri uri,
    File part,
    int maxSize,
    void Function(int) onBytes,
  ) async {
    final client = _client();
    try {
      final response = await _get(client, uri);
      if (response.contentLength > maxSize) {
        throw const AndroidUpdateException('更新包超过清单大小');
      }
      final sink = part.openWrite();
      var received = 0;
      try {
        await for (final chunk in response.timeout(
          const Duration(minutes: 5),
        )) {
          received += chunk.length;
          if (received > maxSize) {
            throw const AndroidUpdateException('更新包超过清单大小');
          }
          sink.add(chunk);
          onBytes(received);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> isValid(File file, AndroidUpdateManifest manifest) async {
    if (!await file.exists() || await file.length() != manifest.size) {
      return false;
    }
    return (await sha256.bind(file.openRead()).first).toString() ==
        manifest.sha256;
  }

  Future<File> download(
    AndroidUpdateManifest manifest, {
    void Function(int bytes)? onBytes,
  }) async {
    final directory = await _cacheDirectory();
    await directory.create(recursive: true);
    final target = File(
      p.join(
        directory.path,
        'remote_send-${manifest.versionCode}-${manifest.sha256}.apk',
      ),
    );
    final part = File('${target.path}.part');
    if (await isValid(target, manifest)) return target;
    if (await target.exists()) await target.delete();
    if (await part.exists()) await part.delete();
    try {
      await (_streamDownload ?? _httpDownload)(
        manifest.uri,
        part,
        manifest.size,
        onBytes ?? (_) {},
      );
      if (!await isValid(part, manifest)) {
        throw const AndroidUpdateException('更新包大小或 SHA-256 校验失败');
      }
      await part.rename(target.path);
      return target;
    } finally {
      if (await part.exists()) await part.delete();
    }
  }
}
