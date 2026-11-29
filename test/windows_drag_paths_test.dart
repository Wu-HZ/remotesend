import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';
import 'package:remote_send/utils/windows_drag_paths.dart';

void main() {
  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.windows);
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test(
    'cached files offer paths and terminal text without network work',
    () async {
      var downloadCalls = 0;
      final paths = WindowsDragPaths(
        cachedPaths: [r'C:\file one.txt', r'C:\two.txt'],
        ensureLocalCopy: (index) async {
          downloadCalls++;
          return index == 0 ? r'C:\file one.txt' : r'C:\two.txt';
        },
      );
      final first = DragItem(suggestedName: 'file one.txt');
      final second = DragItem(suggestedName: 'two.txt');
      addWindowsDragPathFormats(
        item: first,
        paths: paths,
        index: 0,
        includeText: true,
      );
      addWindowsDragPathFormats(
        item: second,
        paths: paths,
        index: 1,
        includeText: false,
      );
      expect(paths.allCached, isTrue);
      expect(first.data.length, 2);
      expect(second.data.length, 1);
      final formats = [
        for (final data in first.data)
          for (final representation in (await data).representations)
            representation.format,
      ];
      expect(formats, contains(Formats.fileUri.codec.encodingFormats.first));
      expect(formats, contains(Formats.plainText.codec.encodingFormats.first));
      expect(
        (await first.data.first).representations.single.serialize(),
        containsPair('data', r'C:\file one.txt'),
      );
      expect(
        (await first.data.last).representations.single.serialize(),
        containsPair('data', r'"C:\file one.txt" C:\two.txt'),
      );
      expect(
        windowsDragTextPaths([r'C:\file one.txt', r'C:\two.txt']),
        r'"C:\file one.txt" C:\two.txt',
      );
      expect(downloadCalls, 0);
    },
  );

  test(
    'uncached paths resolve lazily as one group and share a single fetch',
    () async {
      final calls = <int>[];
      final paths = WindowsDragPaths(
        cachedPaths: [null, r'C:\cached.txt'],
        ensureLocalCopy: (index) async {
          calls.add(index);
          return index == 0 ? r'C:\downloaded.txt' : r'C:\cached.txt';
        },
      );
      final first = DragItem(suggestedName: 'downloaded.txt');
      addWindowsDragPathFormats(
        item: first,
        paths: paths,
        index: 0,
        includeText: true,
      );
      expect(paths.allCached, isFalse);
      expect(calls, isEmpty); // Internal moves do not read path data.
      final fileData = (await first.data.first).representations.single;
      expect(fileData.serialize(), containsPair('type', 'lazy'));
      expect(await (fileData as dynamic).dataProvider(), r'C:\downloaded.txt');
      final textData = (await first.data.last).representations.single;
      expect(
        await (textData as dynamic).dataProvider(),
        r'C:\downloaded.txt C:\cached.txt',
      );
      final result = await Future.wait([
        paths.pathAt(0),
        paths.pathAt(1),
        paths.ensureAt(0),
      ]);
      expect(result, [
        r'C:\downloaded.txt',
        r'C:\cached.txt',
        r'C:\downloaded.txt',
      ]);
      expect(calls, [0, 1]);
    },
  );

  test(
    'a failed file prevents every CF_HDROP path from being returned',
    () async {
      final paths = WindowsDragPaths(
        cachedPaths: [null, null],
        ensureLocalCopy: (index) async => index == 0 ? r'C:\first.txt' : null,
      );
      await expectLater(paths.pathAt(0), throwsStateError);
      await expectLater(paths.pathAt(1), throwsStateError);
    },
  );
}
