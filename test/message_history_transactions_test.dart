import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/models/server_config.dart';
import 'package:remote_send/services/webdav_service.dart';

class _Http extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..findProxy = (_) => 'DIRECT';
}

void main() {
  test(
    'independent clients merge conflicts, create conditionally, and preserve concurrent deletes',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      String? body;
      var version = 0, conflicts = 0, puts = 0;
      final firstReads = <HttpResponse>[];
      var syncFirstReads = true;
      final subscription = http.listen((request) async {
        final data = await utf8.decoder.bind(request).join();
        if (request.method == 'GET') {
          if (syncFirstReads) {
            firstReads.add(request.response);
            if (firstReads.length < 2) return;
            syncFirstReads = false;
            final snapshot = body, stamp = version;
            for (final response in firstReads) {
              response.statusCode = snapshot == null ? 404 : 200;
              if (snapshot != null) {
                response.headers.set('etag', '"$stamp"');
                response.write(snapshot);
              }
              await response.close();
            }
            return;
          }
          request.response.headers.set('etag', '"$version"');
          request.response.write(body ?? '[]');
        } else if (request.method == 'MKCOL') {
          request.response.statusCode = 201;
        } else if (request.method == 'PUT') {
          puts++;
          final match = request.headers.value('if-match');
          final create = request.headers.value('if-none-match');
          if ((create == '*' && body != null) ||
              (match != null && match != '"$version"')) {
            conflicts++;
            request.response.statusCode = 412;
          } else {
            expect(create == '*' || match != null, true);
            body = data;
            version++;
            request.response.statusCode = 204;
          }
        }
        await request.response.close();
      });
      addTearDown(() async {
        await subscription.cancel();
        await http.close(force: true);
      });
      WebDavService service() => WebDavService()
        ..initializeWithServer(
          ServerConfig(
            id: 'test',
            name: 'test',
            serverUrl: 'http://127.0.0.1:${http.port}',
            username: 'synthetic',
            password: 'synthetic',
            createdAt: DateTime(2026),
          ),
        );
      final a = service(), b = service();
      final results = await Future.wait([
        a.mutateMessages('2026-01-01', (rows) => rows..add({'id': 'a'})),
        b.mutateMessages('2026-01-01', (rows) => rows..add({'id': 'b'})),
      ]);
      expect(results.every((r) => r.isSuccess), true);
      expect(
        (jsonDecode(body!) as List).map((r) => r['id']),
        unorderedEquals(['a', 'b']),
      );
      expect(conflicts, greaterThan(0));
      expect(puts, 3);
      firstReads.clear();
      syncFirstReads = true;
      final edits = await Future.wait([
        a.mutateMessages(
          '2026-01-01',
          (rows) => rows..removeWhere((r) => r['id'] == 'a'),
        ),
        b.mutateMessages('2026-01-01', (rows) => rows..add({'id': 'c'})),
      ]);
      expect(edits.every((r) => r.isSuccess), true);
      expect(
        (jsonDecode(body!) as List).map((r) => r['id']),
        unorderedEquals(['b', 'c']),
      );
      expect(conflicts, 2);
    }, _Http()),
  );

  for (final status in [503, 200]) {
    test(
      'GET $status without a strong validator never performs a PUT',
      () => HttpOverrides.runWithHttpOverrides(() async {
        final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        var puts = 0;
        final subscription = http.listen((request) async {
          await request.drain<void>();
          if (request.method == 'PUT') puts++;
          request.response.statusCode = status;
          request.response.write('[{"id":"existing"}]');
          await request.response.close();
        });
        try {
          final service = WebDavService()
            ..initializeWithServer(
              ServerConfig(
                id: 'test',
                name: 'test',
                serverUrl: 'http://127.0.0.1:${http.port}',
                username: 'synthetic',
                password: 'synthetic',
                createdAt: DateTime(2026),
              ),
            );
          expect(
            (await service.mutateMessages(
              '2026-01-01',
              (rows) => [],
            )).isFailure,
            true,
          );
          expect(puts, 0);
        } finally {
          await subscription.cancel();
          await http.close(force: true);
        }
      }, _Http()),
    );
  }
}
