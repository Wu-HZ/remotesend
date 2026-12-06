import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';
import 'package:remote_send/models/server_config.dart';
import 'package:remote_send/services/webdav_service.dart';

class _Http extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? c) =>
      super.createHttpClient(c)..findProxy = (_) => 'DIRECT';
}

void main() {
  test(
    'in-flight folder cancellation interrupts receive before the next file',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final dir = await Directory.systemTemp.createTemp('rs_cancel_folder_');
      final started = Completer<void>(), release = Completer<void>();
      var secondFileGets = 0;
      final subscription = http.listen((request) async {
        await request.drain<void>();
        try {
          if (request.method == 'PROPFIND') {
            request.response.statusCode = 207;
            request.response.headers.contentType = ContentType(
              'application',
              'xml',
            );
            String entry(String name) =>
                '<d:response><d:href>/RemoteSend/Files/folder/$name</d:href><d:propstat><d:prop><d:resourcetype/><d:getcontentlength>1024</d:getcontentlength></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>';
            request.response.write(
              '<d:multistatus xmlns:d="DAV:"><d:response><d:href>/RemoteSend/Files/folder/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>${entry('first.txt')}${entry('second.txt')}</d:multistatus>',
            );
          } else if (request.method == 'GET' &&
              request.uri.path.endsWith('first.txt')) {
            request.response.bufferOutput = false;
            request.response.contentLength = 1024;
            request.response.write('abc');
            await request.response.flush();
            await release.future;
          } else if (request.method == 'GET') {
            secondFileGets++;
          }
          await request.response.close();
        } catch (_) {
          /* Expected aborted connection / incomplete held response. */
        }
      });
      try {
        final service = WebDavService()
          ..initializeWithServer(
            ServerConfig(
              id: 'a',
              name: 'a',
              serverUrl: 'http://127.0.0.1:${http.port}',
              username: 'synthetic',
              password: 'synthetic',
              createdAt: DateTime(2026),
            ),
          );
        final token = CancelToken();
        final download = service.downloadFolder(
          'folder',
          dir.path,
          cancelToken: token,
          onProgress: (name, current, total, done, size) {
            if (done > 0 && !started.isCompleted) started.complete();
          },
        );
        unawaited(
          download.then((result) {
            if (!started.isCompleted) {
              started.completeError(
                StateError(
                  'Download ended before its first chunk: ${result.error}',
                ),
              );
            }
          }),
        );
        await started.future.timeout(const Duration(seconds: 5));
        token.cancel();
        expect(
          (await download.timeout(const Duration(seconds: 2))).isFailure,
          true,
        );
        expect(secondFileGets, 0);
        expect(release.isCompleted, false);
      } finally {
        if (!release.isCompleted) release.complete();
        await subscription.cancel();
        await http.close(force: true);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await dir.delete(recursive: true);
      }
    }, _Http()),
  );
  test(
    'folder download preserves recursively empty directories and honors cancelled collection',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final root = await Directory.systemTemp.createTemp('rs_empty_folder_');
      var requests = 0;
      final subscription = http.listen((req) async {
        requests++;
        await req.drain<void>();
        final path = req.uri.path.endsWith('/')
            ? req.uri.path.substring(0, req.uri.path.length - 1)
            : req.uri.path;
        final children = path.endsWith('/folder')
            ? ['empty']
            : path.endsWith('/empty')
            ? ['nested']
            : <String>[];
        String entry(String p) =>
            '<d:response><d:href>$p/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>';
        req.response.statusCode = 207;
        req.response.headers.contentType = ContentType('application', 'xml');
        req.response.write(
          '<d:multistatus xmlns:d="DAV:">${entry(path)}${children.map((name) => entry('$path/$name')).join()}</d:multistatus>',
        );
        await req.response.close();
      });
      try {
        final service = WebDavService()
          ..initializeWithServer(
            ServerConfig(
              id: 'a',
              name: 'a',
              serverUrl: 'http://127.0.0.1:${http.port}',
              username: 'synthetic',
              password: 'synthetic',
              createdAt: DateTime(2026),
            ),
          );
        final result = await service.downloadFolder('folder', root.path);
        expect(result.isSuccess, true);
        expect(result.data, 0);
        expect(await Directory('${root.path}/empty/nested').exists(), true);
        expect(requests, 3);
        final token = CancelToken()..cancel();
        expect(
          (await service.downloadFolder(
            'folder',
            '${root.path}/cancelled',
            cancelToken: token,
          )).isFailure,
          true,
        );
        expect(requests, 3);
        expect(await Directory('${root.path}/cancelled').exists(), false);
      } finally {
        await subscription.cancel();
        await http.close(force: true);
        await root.delete(recursive: true);
      }
    }, _Http()),
  );
}
