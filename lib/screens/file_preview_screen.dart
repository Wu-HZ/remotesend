import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../l10n/app_localizations.dart';
import '../services/webdav_exceptions.dart';
import '../services/webdav_service.dart';

enum FilePreviewKind {
  text(512 * 1024, '512 KB'),
  image(12 * 1024 * 1024, '12 MB');

  const FilePreviewKind(this.maxBytes, this.limitLabel);
  final int maxBytes;
  final String limitLabel;
}

/// Only formats handled by Flutter's text decoder or built-in image codecs.
FilePreviewKind? previewKindForFileName(String name) {
  final extension = p.extension(name).toLowerCase();
  if ({'.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp'}.contains(extension)) {
    return FilePreviewKind.image;
  }
  if ({
    '.txt',
    '.md',
    '.markdown',
    '.log',
    '.json',
    '.csv',
    '.xml',
    '.yaml',
    '.yml',
    '.ini',
    '.conf',
    '.config',
    '.properties',
    '.html',
    '.css',
    '.js',
    '.ts',
    '.dart',
    '.py',
    '.sh',
    '.sql',
  }.contains(extension)) {
    return FilePreviewKind.text;
  }
  return null;
}

/// Decode common text encodings without accidentally displaying binary data.
String decodePreviewText(Uint8List bytes) {
  if (bytes.length >= 2 &&
      ((bytes[0] == 0xff && bytes[1] == 0xfe) ||
          (bytes[0] == 0xfe && bytes[1] == 0xff))) {
    if (bytes.length.isOdd) throw const FormatException('Invalid UTF-16');
    final littleEndian = bytes[0] == 0xff;
    return String.fromCharCodes([
      for (var index = 2; index < bytes.length; index += 2)
        littleEndian
            ? bytes[index] | (bytes[index + 1] << 8)
            : (bytes[index] << 8) | bytes[index + 1],
    ]);
  }
  if (bytes.contains(0)) throw const FormatException('Binary data');
  final offset =
      bytes.length >= 3 &&
          bytes[0] == 0xef &&
          bytes[1] == 0xbb &&
          bytes[2] == 0xbf
      ? 3
      : 0;
  return utf8.decode(bytes.sublist(offset));
}

enum _PreviewError { tooLarge, encoding, unavailable }

class FilePreviewScreen extends StatefulWidget {
  const FilePreviewScreen({
    super.key,
    required this.file,
    required this.remoteName,
    required this.kind,
    required this.service,
    required this.onDownload,
  });

  final RemoteFile file;
  final String remoteName;
  final FilePreviewKind kind;
  final WebDavService service;
  final VoidCallback onDownload;

  @override
  State<FilePreviewScreen> createState() => _FilePreviewScreenState();
}

class _FilePreviewScreenState extends State<FilePreviewScreen> {
  CancelToken? _cancelToken;
  bool _loading = true;
  Uint8List? _image;
  String? _text;
  _PreviewError? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    _cancelToken?.cancel('preview replaced');
    final token = CancelToken();
    _cancelToken = token;
    setState(() {
      _loading = true;
      _error = null;
      _image = null;
      _text = null;
    });

    if (widget.file.size != null && widget.file.size! > widget.kind.maxBytes) {
      setState(() {
        _loading = false;
        _error = _PreviewError.tooLarge;
      });
      return;
    }

    try {
      final result = await widget.service.readFilePreview(
        widget.remoteName,
        maxBytes: widget.kind.maxBytes,
        cancelToken: token,
      );
      if (!mounted || token.isCancelled) return;
      if (result.isFailure) {
        setState(() {
          _loading = false;
          _error = result.error is WebDavPreviewTooLargeException
              ? _PreviewError.tooLarge
              : _PreviewError.unavailable;
        });
        return;
      }
      final data = result.data!;
      if (data.isEmpty && widget.kind == FilePreviewKind.image) {
        setState(() {
          _loading = false;
          _error = _PreviewError.unavailable;
        });
        return;
      }
      if (widget.kind == FilePreviewKind.text) {
        try {
          final text = decodePreviewText(data);
          setState(() {
            _loading = false;
            _text = text;
          });
        } on FormatException {
          setState(() {
            _loading = false;
            _error = _PreviewError.encoding;
          });
        }
      } else {
        setState(() {
          _loading = false;
          _image = data;
        });
      }
    } catch (_) {
      if (!mounted || token.isCancelled) return;
      setState(() {
        _loading = false;
        _error = _PreviewError.unavailable;
      });
    }
  }

  @override
  void dispose() {
    _cancelToken?.cancel('preview closed');
    super.dispose();
  }

  Widget _errorView(AppLocalizations l10n, String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 40),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            TextButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh),
              label: Text(l10n.retry),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final errorMessage = switch (_error) {
      _PreviewError.tooLarge => l10n.filePreviewTooLarge(
        widget.kind.limitLabel,
      ),
      _PreviewError.encoding => l10n.filePreviewTextEncoding,
      _PreviewError.unavailable => l10n.filePreviewFailed,
      null => null,
    };

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.file.name, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: l10n.download,
            icon: const Icon(Icons.download),
            onPressed: () {
              Navigator.of(context).pop();
              widget.onDownload();
            },
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : errorMessage != null
          ? _errorView(l10n, errorMessage)
          : widget.kind == FilePreviewKind.text
          ? SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: SelectableText(_text ?? ''),
            )
          : InteractiveViewer(
              minScale: 0.5,
              maxScale: 5,
              child: Center(
                child: Image(
                  image: ResizeImage(
                    MemoryImage(_image!),
                    width: 2048,
                    height: 2048,
                    policy: ResizeImagePolicy.fit,
                  ),
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) =>
                      _errorView(l10n, l10n.filePreviewFailed),
                ),
              ),
            ),
    );
  }
}
