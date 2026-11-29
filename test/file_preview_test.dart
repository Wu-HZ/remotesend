import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderImage;
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/l10n/app_localizations.dart';
import 'package:remote_send/screens/file_preview_screen.dart';
import 'package:remote_send/services/webdav_exceptions.dart';
import 'package:remote_send/services/webdav_service.dart';

class _PreviewService extends WebDavService {
  WebDavResult<Uint8List> result = WebDavResult.success(
    Uint8List.fromList(utf8.encode('Hello\n中文')),
  );
  Completer<WebDavResult<Uint8List>>? pending;
  CancelToken? lastToken;
  String? lastPath;
  int? lastLimit;
  int calls = 0;

  @override
  Future<WebDavResult<Uint8List>> readFilePreview(
    String remoteName, {
    required int maxBytes,
    CancelToken? cancelToken,
  }) async {
    calls++;
    lastPath = remoteName;
    lastLimit = maxBytes;
    lastToken = cancelToken;
    return pending?.future ?? result;
  }
}

RemoteFile _file(String name, {int? size}) => RemoteFile(
  name: name,
  path: '/RemoteSend/Files/folder/$name',
  size: size,
  isDirectory: false,
);

Future<Uint8List> _solidPng(int width, int height) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xff4488cc),
  );
  final image = await recorder.endRecording().toImage(width, height);
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('only text and built-in image types are previewable', () {
    expect(previewKindForFileName('NOTE.TXT'), FilePreviewKind.text);
    expect(previewKindForFileName('config.yaml'), FilePreviewKind.text);
    expect(previewKindForFileName('photo.JpEg'), FilePreviewKind.image);
    expect(previewKindForFileName('picture.webp'), FilePreviewKind.image);
    for (final name in [
      'archive.zip',
      'document.pdf',
      'vector.svg',
      'movie.mp4',
      'noext',
    ]) {
      expect(previewKindForFileName(name), isNull, reason: name);
    }
  });

  test(
    'UTF-8 BOM and UTF-16 text are decoded; binary and malformed text are rejected',
    () {
      expect(
        decodePreviewText(
          Uint8List.fromList([0xef, 0xbb, 0xbf, ...utf8.encode('中文')]),
        ),
        '中文',
      );
      expect(
        decodePreviewText(Uint8List.fromList([0xff, 0xfe, 0x41, 0x00])),
        'A',
      );
      expect(
        decodePreviewText(Uint8List.fromList([0xfe, 0xff, 0x00, 0x41])),
        'A',
      );
      expect(
        () => decodePreviewText(Uint8List.fromList([0x41, 0x00])),
        throwsFormatException,
      );
      expect(
        () => decodePreviewText(Uint8List.fromList([0xc3, 0x28])),
        throwsFormatException,
      );
    },
  );

  Future<void> show(
    WidgetTester tester,
    _PreviewService service, {
    String name = 'note.txt',
    int? size,
    FilePreviewKind kind = FilePreviewKind.text,
    VoidCallback? onDownload,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: FilePreviewScreen(
          file: _file(name, size: size),
          remoteName: 'folder/$name',
          kind: kind,
          service: service,
          onDownload: onDownload ?? () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'text preview loads a nested remote file and displays selectable content',
    (tester) async {
      final service = _PreviewService();
      await show(tester, service);
      expect(service.lastPath, 'folder/note.txt');
      expect(service.lastLimit, FilePreviewKind.text.maxBytes);
      expect(find.text('Hello\n中文'), findsOneWidget);
      expect(find.byType(SelectableText), findsOneWidget);
      expect(find.byTooltip('下载'), findsOneWidget);
    },
  );

  testWidgets('image preview uses the internal zoom view and bounded decoder', (
    tester,
  ) async {
    // One-pixel PNG, so the test never needs a remote image or file handler.
    final service = _PreviewService()
      ..result = WebDavResult.success(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/6K8AAAAASUVORK5CYII=',
        ),
      );
    await show(tester, service, name: 'photo.PNG', kind: FilePreviewKind.image);
    expect(service.lastLimit, FilePreviewKind.image.maxBytes);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    final image = tester.widget<Image>(find.byType(Image));
    final resized = image.image as ResizeImage;
    expect(resized.width, 2048);
    expect(resized.height, 2048);
    expect(resized.policy, ResizeImagePolicy.fit);
  });

  for (final (width, height) in [(2400, 800), (800, 2400)]) {
    testWidgets(
      'image preview keeps $width x $height aspect ratio after decoding',
      (tester) async {
        final bytes = await tester.runAsync(() => _solidPng(width, height));
        final service = _PreviewService()
          ..result = WebDavResult.success(bytes!);
        await show(
          tester,
          service,
          name: 'photo.png',
          kind: FilePreviewKind.image,
        );
        for (var attempt = 0; attempt < 100; attempt++) {
          final rendered = tester.renderObject<RenderImage>(
            find.byType(RawImage),
          );
          if (rendered.image != null) break;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        final image = tester
            .renderObject<RenderImage>(find.byType(RawImage))
            .image!;
        expect(image.width, lessThanOrEqualTo(2048));
        expect(image.height, lessThanOrEqualTo(2048));
        expect(image.width / image.height, closeTo(width / height, 0.015));
      },
    );
  }

  testWidgets(
    'download action closes the preview and invokes the normal download',
    (tester) async {
      var downloads = 0;
      final service = _PreviewService();
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => FilePreviewScreen(
                      file: _file('note.txt'),
                      remoteName: 'folder/note.txt',
                      kind: FilePreviewKind.text,
                      service: service,
                      onDownload: () => downloads++,
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('下载'));
      await tester.pumpAndSettle();
      expect(downloads, 1);
      expect(find.byType(FilePreviewScreen), findsNothing);
    },
  );

  testWidgets('a corrupt image shows a retry action instead of crashing', (
    tester,
  ) async {
    final service = _PreviewService()
      ..result = WebDavResult.success(Uint8List.fromList([0, 1, 2, 3]));
    await show(
      tester,
      service,
      name: 'broken.png',
      kind: FilePreviewKind.image,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('无法预览此文件'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
  });

  testWidgets(
    'known oversized files are rejected without requesting any bytes',
    (tester) async {
      final service = _PreviewService();
      await show(tester, service, size: FilePreviewKind.text.maxBytes + 1);
      expect(service.calls, 0);
      expect(find.textContaining('512 KB'), findsOneWidget);
      expect(find.byTooltip('下载'), findsOneWidget);
    },
  );

  testWidgets('network failure shows localized guidance and a retry action', (
    tester,
  ) async {
    final service = _PreviewService()
      ..result = const WebDavResult.failure(
        WebDavServerException(message: 'unavailable'),
      );
    await show(tester, service);
    expect(find.textContaining('无法预览此文件'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
  });

  testWidgets(
    'unknown-size over-limit and invalid text show localized guidance',
    (tester) async {
      final service = _PreviewService()
        ..result = const WebDavResult.failure(WebDavPreviewTooLargeException());
      await show(tester, service);
      expect(find.textContaining('512 KB'), findsOneWidget);
      service.result = WebDavResult.success(Uint8List.fromList([0xff]));
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(find.textContaining('UTF-8'), findsOneWidget);
      expect(service.calls, 2);
    },
  );

  testWidgets('closing the preview cancels in-flight network reading', (
    tester,
  ) async {
    final service = _PreviewService()
      ..pending = Completer<WebDavResult<Uint8List>>();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: FilePreviewScreen(
          file: _file('note.txt'),
          remoteName: 'folder/note.txt',
          kind: FilePreviewKind.text,
          service: service,
          onDownload: () {},
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    final token = service.lastToken!;
    await tester.pumpWidget(const SizedBox());
    expect(token.isCancelled, isTrue);
    service.pending!.complete(WebDavResult.success(Uint8List.fromList([65])));
    await tester.pump();
  });
}
