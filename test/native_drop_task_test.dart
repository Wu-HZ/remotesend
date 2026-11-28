import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/utils/native_drop_task.dart';

void main() {
  test(
    'drop callback returns before transfer work starts or finishes',
    () async {
      final transfer = Completer<void>();
      var started = false;
      final errors = <Object>[];

      runAfterNativeDrop(() {
        started = true;
        return transfer.future;
      }, onError: (error, _) => errors.add(error));
      expect(started, isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(started, isTrue);
      expect(transfer.isCompleted, isFalse);

      transfer.complete();
      await transfer.future;
      expect(errors, isEmpty);
    },
  );

  test('drop task errors are reported, not unhandled', () async {
    final reported = Completer<Object>();
    runAfterNativeDrop(
      () async => throw StateError('transfer failed'),
      onError: (error, _) => reported.complete(error),
    );
    expect(await reported.future, isA<StateError>());
  });
}
