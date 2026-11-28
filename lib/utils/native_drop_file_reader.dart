import 'dart:async';
import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

class IncompleteNativeFileDrop implements Exception {
  const IncompleteNativeFileDrop();
}

/// Request *all* file URIs before the native drop callback returns. A failed
/// item must not silently turn a multi-file drop into a partial upload.
Future<List<XFile>> readNativeDroppedFiles(DropSession session) async {
  final reads = <Future<Uri?>>[];
  var missingItem = session.items.isEmpty;
  for (final item in session.items) {
    final reader = item.dataReader;
    if (reader == null || !reader.canProvide(Formats.fileUri)) {
      missingItem = true;
      continue;
    }
    final completer = Completer<Uri?>();
    final progress = reader.getValue<Uri>(
      Formats.fileUri,
      (uri) {
        if (!completer.isCompleted) completer.complete(uri);
      },
      onError: (_) {
        if (!completer.isCompleted) completer.complete(null);
      },
    );
    if (progress == null && !completer.isCompleted) {
      missingItem = true;
    } else {
      reads.add(completer.future);
    }
  }

  if (missingItem || reads.length != session.items.length) {
    throw const IncompleteNativeFileDrop();
  }
  List<Uri?> uris;
  try {
    uris = await Future.wait(reads).timeout(const Duration(seconds: 30));
  } on TimeoutException {
    throw const IncompleteNativeFileDrop();
  }
  if (uris.any((uri) => uri == null || !uri.isScheme('file'))) {
    throw const IncompleteNativeFileDrop();
  }
  try {
    return [for (final uri in uris) XFile(uri!.toFilePath(windows: true))];
  } catch (_) {
    throw const IncompleteNativeFileDrop();
  }
}

/// Validate before enqueueing any item, so a vanished file does not cause a
/// silent partial upload. This runs *after* the OLE drop callback has returned.
Future<void> validateNativeDroppedFiles(List<XFile> files) async {
  if (files.isEmpty) throw const IncompleteNativeFileDrop();
  for (final file in files) {
    final type = await FileSystemEntity.type(file.path);
    if (type != FileSystemEntityType.file &&
        type != FileSystemEntityType.directory) {
      throw const IncompleteNativeFileDrop();
    }
  }
}
