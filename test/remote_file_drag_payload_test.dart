import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/services/webdav_service.dart';
import 'package:remote_send/utils/remote_file_drag_payload.dart';

void main() {
  test('drag payload round-trips selected remote files and local paths', () {
    final files = [
      RemoteFile(
        name: 'report.txt',
        path: '/RemoteSend/Files/report.txt',
        size: 24,
        modifiedTime: DateTime.utc(2026, 11, 20),
        eTag: 'etag-1',
        isDirectory: false,
      ),
      const RemoteFile(
        name: 'photos',
        path: '/RemoteSend/Files/photos',
        isDirectory: true,
      ),
    ];
    final payload = createRemoteFileDragPayload(files);
    expect(payload.containsKey('localPaths'), isFalse);

    final decodedFiles = remoteFilesFromDragPayload(payload)!;
    expect(decodedFiles.map((file) => file.name), ['report.txt', 'photos']);
    expect(decodedFiles.map((file) => file.path), [
      '/RemoteSend/Files/report.txt',
      '/RemoteSend/Files/photos',
    ]);
    expect(decodedFiles.map((file) => file.isDirectory), [false, true]);
    expect(decodedFiles.first.modifiedTime, files.first.modifiedTime);
    expect(decodedFiles.first.eTag, 'etag-1');
    expect(remoteFilesFromDragPayload({'type': 'unknown'}), isNull);
  });
}
