import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/utils/external_drop_upload_path.dart';

void main() {
  test(
    'external drops on the file tab target the folder visible at drop time',
    () {
      final destination = externalDropUploadBasePath(
        filesTabActive: true,
        currentPath: 'projects/reports',
      );
      expect(destination, '/RemoteSend/Files/projects/reports');
      expect(
        externalDropUploadBasePath(filesTabActive: true, currentPath: ''),
        '/RemoteSend/Files',
      );
    },
  );

  test('external drops on other tabs still target the root', () {
    expect(
      externalDropUploadBasePath(
        filesTabActive: false,
        currentPath: 'projects/reports',
      ),
      '/RemoteSend/Files',
    );
  });
}
