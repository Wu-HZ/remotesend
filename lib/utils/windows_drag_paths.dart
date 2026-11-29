import 'package:super_drag_and_drop/super_drag_and_drop.dart';

/// A terminal (or another file-drop-only target) needs a real local path.
/// Resolve all selected files together so CF_HDROP never exposes a subset if
/// one remote download fails. Virtual file targets remain free to request only
/// the content they need, and internal drops only inspect localData.
class WindowsDragPaths {
  WindowsDragPaths({
    required List<String?> cachedPaths,
    required Future<String?> Function(int index) ensureLocalCopy,
  }) : _cachedPaths = cachedPaths,
       _ensureLocalCopy = ensureLocalCopy,
       _resolutions = List.filled(cachedPaths.length, null);

  final List<String?> _cachedPaths;
  final Future<String?> Function(int index) _ensureLocalCopy;
  final List<Future<String>?> _resolutions;
  Future<List<String>>? _prepared;

  bool get allCached =>
      _cachedPaths.isNotEmpty && _cachedPaths.every((path) => path != null);

  String? cachedPathAt(int index) => allCached ? _cachedPaths[index] : null;

  Future<List<String>> get paths => _prepared ??= _prepare();

  Future<String> ensureAt(int index) => _resolutions[index] ??= _resolve(index);

  Future<String> _resolve(int index) async {
    final path = await _ensureLocalCopy(index);
    if (path == null) {
      throw StateError('Unable to prepare every dragged file.');
    }
    return path;
  }

  Future<List<String>> _prepare() async {
    final result = <String>[];
    for (var index = 0; index < _cachedPaths.length; index++) {
      result.add(await ensureAt(index));
    }
    return result;
  }

  Future<String> pathAt(int index) async => (await paths)[index];
}

String windowsDragTextPaths(Iterable<String> paths) => paths
    .map((path) {
      // Explorer inserts quoted absolute paths when they contain whitespace.
      return path.contains(RegExp(r'\s')) ? '"$path"' : path;
    })
    .join(' ');

void addWindowsDragPathFormats({
  required DragItem item,
  required WindowsDragPaths paths,
  required int index,
  required bool includeText,
}) {
  final cachedPath = paths.cachedPathAt(index);
  if (cachedPath != null) {
    item.add(Formats.fileUri(Uri.file(cachedPath, windows: true)));
  } else {
    item.add(
      Formats.fileUri.lazy(
        () async => Uri.file(await paths.pathAt(index), windows: true),
      ),
    );
  }
  // Some terminals accept CF_HDROP, others accept CF_UNICODETEXT. Only the
  // first drag item advertises text; the list represents the entire selection.
  if (includeText) {
    if (paths.allCached) {
      item.add(
        Formats.plainText(
          windowsDragTextPaths(paths._cachedPaths.cast<String>()),
        ),
      );
    } else {
      item.add(
        Formats.plainText.lazy(
          () async => windowsDragTextPaths(await paths.paths),
        ),
      );
    }
  }
}
