import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:super_clipboard/super_clipboard.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';
import 'package:remote_send/l10n/app_localizations.dart';
import 'package:remote_send/models/server_config.dart';
import 'package:remote_send/services/webdav_service.dart';
import 'package:remote_send/utils/remote_file_drag_payload.dart';
import 'package:remote_send/widgets/server_list_panel.dart';

class _Item extends DropItem {
  _Item(this.localData);

  @override
  final Object? localData;

  @override
  bool canProvide(DataFormat format) => false;

  @override
  DataReader? get dataReader => null;

  @override
  List<PlatformFormat> get platformFormats => const [];
}

class _Session extends DropSession {
  _Session(Object payload) : items = [_Item(payload)];

  @override
  final List<DropItem> items;

  final ChangeNotifier disposed = ChangeNotifier();

  @override
  Listenable get onDisposed => disposed;

  @override
  Set<DropOperation> get allowedOperations => {DropOperation.copy};
}

void main() {
  testWidgets('cross-server native drop returns before downloading', (
    tester,
  ) async {
    final source = ServerConfig(
      id: 'a',
      name: 'A',
      serverUrl: 'https://example.org/a',
      username: 'user',
      password: 'password',
      createdAt: DateTime(2026),
    );
    final destination = ServerConfig(
      id: 'b',
      name: 'B',
      serverUrl: 'https://example.org/b',
      username: 'user',
      password: 'password',
      createdAt: DateTime(2026),
    );
    final work = Completer<void>();
    var started = false;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: ServerListPanel(
                l10n: AppLocalizations.of(context)!,
                servers: [source, destination],
                activeServer: source,
                onServerSelected: (_) {},
                useNativeDragAndDrop: true,
                onFileDropped: (_, _) {
                  started = true;
                  return work.future;
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final region = tester.widgetList<DropRegion>(find.byType(DropRegion)).last;
    final session = _Session(
      createRemoteFileDragPayload([
        const RemoteFile(
          name: 'file.txt',
          path: '/RemoteSend/Files/file.txt',
          isDirectory: false,
        ),
      ]),
    );
    final event = PerformDropEvent(
      session: session,
      position: DropPosition(local: Offset.zero, global: Offset.zero),
      acceptedOperation: DropOperation.copy,
    );
    await region
        .onPerformDrop(event)
        .timeout(const Duration(milliseconds: 100));
    expect(started, isFalse);
    await tester.pump(const Duration(milliseconds: 1));
    expect(started, isTrue);
    expect(work.isCompleted, isFalse);
    work.complete();
    await tester.pumpAndSettle();
  });
}
