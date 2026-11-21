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
    const paths = ['C:/Downloads/report.txt', 'C:/Downloads/photos'];

    final payload = createRemoteFileDragPayload(files, paths);

    final decodedFiles = remoteFilesFromDragPayload(payload)!;
    expect(decodedFiles.map((file) => file.name), ['report.txt', 'photos']);
    expect(decodedFiles.map((file) => file.path), [
      '/RemoteSend/Files/report.txt',
      '/RemoteSend/Files/photos',
    ]);
    expect(decodedFiles.map((file) => file.isDirectory), [false, true]);
    expect(decodedFiles.first.modifiedTime, files.first.modifiedTime);
    expect(decodedFiles.first.eTag, 'etag-1');
    expect(localPathsFromDragPayload(payload), paths);
    expect(remoteFilesFromDragPayload({'type': 'unknown'}), isNull);
    expect(localPathsFromDragPayload({'type': 'unknown'}), isNull);
  });

  test('drag payload requires the same number of files and local paths', () {
    expect(
      () => createRemoteFileDragPayload(const [
        RemoteFile(
          name: 'report.txt',
          path: '/RemoteSend/Files/report.txt',
          isDirectory: false,
        ),
      ], const []),
      throwsArgumentError,
    );
  });
}
