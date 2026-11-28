import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/services/webdav_service.dart';
import 'package:remote_send/utils/share_file_paths.dart';

void main() {
  const files = [
    RemoteFile(
      name: 'a.txt',
      path: '/RemoteSend/Files/a.txt',
      isDirectory: false,
    ),
    RemoteFile(
      name: 'b.txt',
      path: '/RemoteSend/Files/b.txt',
      isDirectory: false,
    ),
  ];

  test('shares every selected file only after all copies are ready', () async {
    final result = await prepareShareFilePaths(
      files,
      (file) async => '/tmp/${file.name}',
    );
    expect(result.paths, ['/tmp/a.txt', '/tmp/b.txt']);
    expect(result.failedFile, isNull);
  });

  test(
    'a failed second download cannot produce a partial share list',
    () async {
      final attempted = <String>[];
      final result = await prepareShareFilePaths(files, (file) async {
        attempted.add(file.name);
        return file.name == 'a.txt' ? '/tmp/a.txt' : null;
      });
      expect(attempted, ['a.txt', 'b.txt']);
      expect(result.paths, isEmpty);
      expect(result.failedFile, same(files.last));
    },
  );
}
