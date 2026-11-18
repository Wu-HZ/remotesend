import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/models/server_config.dart';
import 'package:remote_send/services/webdav_exceptions.dart';
import 'package:remote_send/services/webdav_service.dart';

void main() {
  test(
    'WebDAV preview reads only the selected nested file and enforces the limit',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final requestedPaths = <String>[];
      List<int> response = utf8.encode('abc');
      var reportLength = true;
      final subscription = server.listen((request) async {
        requestedPaths.add('${request.method} ${request.uri.path}');
        if (request.method == 'OPTIONS') {
          request.response.statusCode = 200;
        } else if (request.method == 'GET') {
          if (reportLength) {
            request.response.headers.contentLength = response.length;
          }
          request.response.add(response);
        } else {
          request.response.statusCode = 405;
        }
        await request.response.close();
      });
      addTearDown(() async {
        await subscription.cancel();
        await server.close(force: true);
      });
      final service = WebDavService()
        ..initializeWithServer(
          ServerConfig(
            id: 'local',
            name: 'Local',
            serverUrl: 'http://127.0.0.1:${server.port}',
            username: 'user',
            password: 'pass',
            createdAt: DateTime(2026),
          ),
        );
      final small = await service.readFilePreview('子目录/note.txt', maxBytes: 10);
      expect(utf8.decode(small.dataOrThrow), 'abc');
      expect(
        requestedPaths.any(
          (path) =>
              Uri.decodeFull(path).endsWith('/RemoteSend/Files/子目录/note.txt'),
        ),
        isTrue,
        reason: '$requestedPaths',
      );

      response = List<int>.filled(128, 65);
      final large = await service.readFilePreview('子目录/note.txt', maxBytes: 10);
      expect(large.error, isA<WebDavPreviewTooLargeException>());

      // The limit still applies when the server omits Content-Length.
      reportLength = false;
      final streamed = await service.readFilePreview(
        '子目录/note.txt',
        maxBytes: 10,
      );
      expect(streamed.error, isA<WebDavPreviewTooLargeException>());
    },
  );
}
