import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:super_clipboard/super_clipboard.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';
import 'package:remote_send/utils/native_drop_file_reader.dart';

class _Reader implements DataReader {
  _Reader(
    this.uri, {
    this.supported = true,
    this.fail = false,
    this.noCallback = false,
  });

  final Uri? uri;
  final bool supported;
  final bool fail;
  final bool noCallback;
  int requests = 0;

  @override
  bool canProvide(DataFormat format) => supported;

  @override
  ReadProgress? getValue<T extends Object>(
    ValueFormat<T> format,
    AsyncValueChanged<T?> onValue, {
    ValueChanged<Object>? onError,
  }) {
    requests++;
    if (fail) {
      onError?.call(StateError('Cannot read file'));
    } else if (!noCallback) {
      onValue(uri as T?);
    }
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Item extends DropItem {
  _Item(this.dataReader);

  @override
  final DataReader? dataReader;

  @override
  Object? get localData => null;

  @override
  List<PlatformFormat> get platformFormats => const [];

  @override
  bool canProvide(DataFormat format) => dataReader?.canProvide(format) ?? false;
}

class _Session extends DropSession {
  _Session(List<_Reader?> readers) : items = readers.map(_Item.new).toList();

  @override
  final List<DropItem> items;

  final ChangeNotifier disposed = ChangeNotifier();

  @override
  Listenable get onDisposed => disposed;

  @override
  Set<DropOperation> get allowedOperations => {DropOperation.copy};
}

void main() {
  test(
    'all paths are requested before the native drop callback returns',
    () async {
      final readers = [
        _Reader(Uri.file(r'C:\Documents\first.txt', windows: true)),
        _Reader(Uri.file(r'C:\Documents\second.txt', windows: true)),
      ];
      final pending = readNativeDroppedFiles(_Session(readers));
      expect(readers.map((reader) => reader.requests), [1, 1]);
      final files = await pending;
      expect(files.map((file) => file.path), [
        r'C:\Documents\first.txt',
        r'C:\Documents\second.txt',
      ]);
    },
  );

  test('failed item rejects the whole drop rather than skipping it', () async {
    final readers = [
      _Reader(Uri.file(r'C:\Documents\first.txt', windows: true)),
      _Reader(null, fail: true),
    ];
    await expectLater(
      readNativeDroppedFiles(_Session(readers)),
      throwsA(isA<IncompleteNativeFileDrop>()),
    );
  });

  test(
    'unsupported, missing and unreadable entries reject the whole drop',
    () async {
      for (final readers in [
        [
          _Reader(Uri.file(r'C:\first.txt', windows: true)),
          _Reader(null, supported: false),
        ],
        [_Reader(Uri.file(r'C:\first.txt', windows: true)), null],
        [
          _Reader(Uri.file(r'C:\first.txt', windows: true)),
          _Reader(null, noCallback: true),
        ],
        [
          _Reader(Uri.file(r'C:\first.txt', windows: true)),
          _Reader(Uri.parse('https://example.org/file')),
        ],
      ]) {
        await expectLater(
          readNativeDroppedFiles(_Session(readers)),
          throwsA(isA<IncompleteNativeFileDrop>()),
        );
      }
    },
  );

  test('missing paths reject the entire group before enqueueing', () async {
    final root = await Directory.systemTemp.createTemp('remotesend-drop-test-');
    addTearDown(() => root.delete(recursive: true));
    final existing = File('${root.path}${Platform.pathSeparator}ok.txt');
    await existing.writeAsString('ok');
    await expectLater(
      validateNativeDroppedFiles([
        XFile(existing.path),
        XFile('${root.path}${Platform.pathSeparator}missing.txt'),
      ]),
      throwsA(isA<IncompleteNativeFileDrop>()),
    );
    await validateNativeDroppedFiles([XFile(existing.path), XFile(root.path)]);
  });
}
