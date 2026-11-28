import 'dart:async';

/// Finish the platform drop callback before starting file or network I/O.
///
/// The Windows OLE drop target waits for onPerformDrop to return. Only call
/// this after reading any localData and *requesting* any DataReader values;
/// data requests must be started while the drop session is still valid.
void runAfterNativeDrop(
  Future<void> Function() task, {
  required void Function(Object error, StackTrace stackTrace) onError,
}) {
  unawaited(
    Future<void>.delayed(Duration.zero, task).catchError(
      (Object error, StackTrace stackTrace) => onError(error, stackTrace),
    ),
  );
}
