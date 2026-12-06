import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/models/server_config.dart';
import 'package:remote_send/services/webdav_service.dart';

class _Http extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? c) =>
      super.createHttpClient(c)..findProxy = (_) => 'DIRECT';
}

void main() {
  test(
    'snapshot pins URL and credentials even when the same server ID is edited',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final a = await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
          b = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final uploads = <String>[];
      final subscriptions = [
        for (final pair in [(a, 'A'), (b, 'B')])
          pair.$1.listen((request) async {
            final data = await utf8.decoder.bind(request).join();
            if (request.headers.value('authorization') !=
                'Basic ${base64Encode(utf8.encode('user${pair.$2}:pass${pair.$2}'))}') {
              request.response.statusCode = 401;
              request.response.headers.set(
                'www-authenticate',
                'Basic realm="test"',
              );
            } else if (request.method == 'PUT') {
              expect(data, 'payload');
              uploads.add(pair.$2);
              request.response.statusCode = 201;
            } else if (request.method == 'MKCOL') {
              request.response.statusCode = 201;
            }
            await request.response.close();
          }),
      ];
      final dir = await Directory.systemTemp.createTemp('rs_source_pin_');
      try {
        final file = File('${dir.path}/test.txt');
        await file.writeAsString('payload');
        ServerConfig config(HttpServer server, String name) => ServerConfig(
          id: 'same-id',
          name: name,
          serverUrl: 'http://127.0.0.1:${server.port}',
          username: 'user$name',
          password: 'pass$name',
          createdAt: DateTime(2026),
        );
        final selected = WebDavService()..initializeWithServer(config(a, 'A'));
        final pinned = selected.snapshot();
        selected.initializeWithServer(config(b, 'B'));
        final result = await pinned.uploadFileToPath(
          file.path,
          '/RemoteSend/Files/test.txt',
        );
        expect(result.isSuccess, true, reason: result.error?.toString());
        expect(uploads, ['A']);
        expect(
          (await selected.uploadFileToPath(
            file.path,
            '/RemoteSend/Files/test.txt',
          )).isSuccess,
          true,
        );
        expect(uploads, ['A', 'B']);
      } finally {
        for (final subscription in subscriptions) {
          await subscription.cancel();
        }
        await a.close(force: true);
        await b.close(force: true);
        await dir.delete(recursive: true);
      }
    }, _Http()),
  );
}
