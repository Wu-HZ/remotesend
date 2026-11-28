import '../services/webdav_service.dart';

/// Resolve every selected file before opening the share sheet. Never silently
/// offer only a subset when one of the downloads/cached files is unavailable.
Future<({List<String> paths, RemoteFile? failedFile})> prepareShareFilePaths(
  List<RemoteFile> files,
  Future<String?> Function(RemoteFile file) ensureLocalCopy,
) async {
  final paths = <String>[];
  for (final file in files) {
    final path = await ensureLocalCopy(file);
    if (path == null) return (paths: <String>[], failedFile: file);
    paths.add(path);
  }
  return (paths: paths, failedFile: null);
}
