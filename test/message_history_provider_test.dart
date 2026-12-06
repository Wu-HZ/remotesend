import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/providers/message_history_provider.dart';
import 'package:remote_send/providers/webdav_provider.dart';
import 'package:remote_send/services/webdav_exceptions.dart';
import 'package:remote_send/services/webdav_service.dart';

class _FakeWebDavService extends WebDavService {
  _FakeWebDavService(this.content, {this.datesCompleter});

  final String content;
  final Completer<WebDavResult<List<String>>>? datesCompleter;
  int readCount = 0;

  @override
  Future<WebDavResult<String>> readMessagesFile(String date) async {
    readCount++;
    return WebDavResult.success(content);
  }

  @override
  Future<WebDavResult<List<String>>> listMessageDates() {
    return datesCompleter?.future ??
        Future.value(const WebDavResult.success(<String>[]));
  }
}

class _DelayedHistory extends WebDavService {
  final requests = <String, Completer<WebDavResult<String>>>{};
  @override
  Future<WebDavResult<String>> readMessagesFile(String date) =>
      (requests[date] ??= Completer<WebDavResult<String>>()).future;
  @override
  Future<WebDavResult<List<String>>> listMessageDates() async =>
      const WebDavResult.success([]);
}

void main() {
  for (final remote in [false, true]) {
    test(
      'late history response cannot replace selected date (remote=$remote)',
      () async {
        final service = _DelayedHistory();
        final container = ProviderContainer(
          overrides: [webDavTextServiceProvider.overrideWithValue(service)],
        );
        addTearDown(container.dispose);
        final n = container.read(messageHistoryProvider.notifier);
        container.read(selectedDateProvider.notifier).state = '2026-01-01';
        final old = remote
            ? n.refreshFromRemoteChange('2026-01-01')
            : n.loadMessagesForDate('2026-01-01');
        container.read(selectedDateProvider.notifier).state = '2026-01-02';
        final current = n.loadMessagesForDate('2026-01-02');
        service.requests['2026-01-02']!.complete(
          const WebDavResult.success('[]'),
        );
        await current;
        service.requests['2026-01-01']!.complete(
          const WebDavResult.success(
            '[{"id":"old","content":"old date","senderName":"remote","timestamp":"2026-01-01T00:00:00Z"}]',
          ),
        );
        await old;
        expect(container.read(messageHistoryProvider).messages, isEmpty);
        expect(container.read(messageHistoryProvider).isLoading, false);
      },
    );
  }
  test('active text refresh does not wait for the date list', () async {
    final datesCompleter = Completer<WebDavResult<List<String>>>();
    addTearDown(() {
      if (!datesCompleter.isCompleted) {
        datesCompleter.complete(const WebDavResult.success(<String>[]));
      }
    });
    final activeService = _FakeWebDavService(
      '[]',
      datesCompleter: datesCompleter,
    );
    final container = ProviderContainer(
      overrides: [webDavTextServiceProvider.overrideWithValue(activeService)],
    );
    addTearDown(container.dispose);
    container.read(selectedDateProvider.notifier).state = '2026-09-01';

    final messages = await container
        .read(messageHistoryProvider.notifier)
        .refreshFromRemoteChange('2026-09-01')
        .timeout(const Duration(seconds: 1));

    expect(messages, isEmpty);
    expect(datesCompleter.isCompleted, isFalse);
    datesCompleter.complete(const WebDavResult.success(<String>[]));
  });

  test('remote text refresh can read a non-active WebDAV service', () async {
    final activeService = _FakeWebDavService('[]');
    final sourceService = _FakeWebDavService('''
[
  {
    "id": "message-1",
    "content": "from another server",
    "senderName": "Phone A",
    "isLocal": false,
    "timestamp": "2026-09-01T12:00:00.000Z"
  }
]
''');
    final container = ProviderContainer(
      overrides: [webDavTextServiceProvider.overrideWithValue(activeService)],
    );
    addTearDown(container.dispose);

    final messages = await container
        .read(messageHistoryProvider.notifier)
        .refreshFromRemoteChange(
          '2026-09-01',
          serviceOverride: sourceService,
          updateUi: false,
        );

    expect(activeService.readCount, 0);
    expect(sourceService.readCount, 1);
    expect(messages?.single.content, 'from another server');
    expect(container.read(messageHistoryProvider).messages, isEmpty);
  });
}
