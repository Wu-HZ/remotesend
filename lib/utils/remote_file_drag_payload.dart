import '../services/webdav_service.dart';

const _remoteFileDragPayloadType = 'com.remotesend.remote-files.v1';

Map<String, Object?> createRemoteFileDragPayload(
  List<RemoteFile> files,
  List<String> localPaths,
) {
  if (files.length != localPaths.length) {
    throw ArgumentError('Each dragged file must have a local path.');
  }
  return {
    'type': _remoteFileDragPayloadType,
    'localPaths': localPaths,
    'files': [
      for (final file in files)
        {
          'name': file.name,
          'path': file.path,
          'size': file.size,
          'modifiedTime': file.modifiedTime?.toIso8601String(),
          'eTag': file.eTag,
          'isDirectory': file.isDirectory,
        },
    ],
  };
}

List<RemoteFile>? remoteFilesFromDragPayload(Object? payload) {
  if (payload is! Map || payload['type'] != _remoteFileDragPayloadType) {
    return null;
  }
  final entries = payload['files'];
  if (entries is! List || entries.isEmpty) return null;

  final files = <RemoteFile>[];
  for (final entry in entries) {
    if (entry is! Map) return null;
    final name = entry['name'];
    final path = entry['path'];
    final isDirectory = entry['isDirectory'];
    final size = entry['size'];
    final modifiedTime = entry['modifiedTime'];
    final eTag = entry['eTag'];
    if (name is! String ||
        path is! String ||
        isDirectory is! bool ||
        (size != null && size is! int) ||
        (modifiedTime != null && modifiedTime is! String) ||
        (eTag != null && eTag is! String)) {
      return null;
    }
    files.add(
      RemoteFile(
        name: name,
        path: path,
        size: size as int?,
        modifiedTime: modifiedTime == null
            ? null
            : DateTime.tryParse(modifiedTime as String),
        eTag: eTag as String?,
        isDirectory: isDirectory,
      ),
    );
  }
  return files;
}

List<String>? localPathsFromDragPayload(Object? payload) {
  if (payload is! Map || payload['type'] != _remoteFileDragPayloadType) {
    return null;
  }
  final paths = payload['localPaths'];
  if (paths is! List || paths.isEmpty || paths.any((path) => path is! String)) {
    return null;
  }
  return paths.cast<String>();
}
