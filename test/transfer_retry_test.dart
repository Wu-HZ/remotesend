import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/l10n/app_localizations.dart';
import 'package:remote_send/models/app_config.dart';
import 'package:remote_send/models/upload_queue.dart';
import 'package:remote_send/models/download_queue.dart';
import 'package:remote_send/providers/config_provider.dart';
import 'package:remote_send/providers/download_path_provider.dart';
import 'package:remote_send/providers/upload_queue_provider.dart';
import 'package:remote_send/providers/download_state_provider.dart';
import 'package:remote_send/screens/transfer_queue_screen.dart';
import 'package:remote_send/services/config_service.dart';
import 'package:remote_send/services/download_path_service.dart';
import 'package:remote_send/services/webdav_service.dart';

class _Config extends ConfigNotifier {
  _Config() : super(ConfigService()) {
    state = AsyncData(AppConfig());
  }
}

class _Paths extends DownloadPathService {
  @override
  Future<String> rootPath(String configuredDirectory) async => '/synthetic';
}

class _Uploads extends UploadQueueNotifier {
  _Uploads(Ref ref) : super(WebDavService(), ref) {
    state = const UploadQueueState(
      items: [
        UploadItem(
          id: 'u',
          localPath: 'u',
          remotePath: 'u',
          fileName: 'failed-upload',
          fileSize: 1,
          status: UploadStatus.failed,
        ),
      ],
    );
  }
  final retries = <String?>[];
  @override
  void retryFailed([String? id]) {
    retries.add(id);
  }
}

class _Downloads extends DownloadStateNotifier {
  _Downloads() : super(WebDavService()) {
    state = const DownloadState(
      items: [
        DownloadItem(
          id: 'd',
          remotePath: 'd',
          localPath: 'd',
          fileName: 'failed-download',
          fileSize: 1,
          status: DownloadStatus.failed,
        ),
      ],
    );
  }
  final retries = <String?>[];
  @override
  void retryFailed([String? id]) {
    retries.add(id);
  }
}

void main() {
  testWidgets(
    'F16 failed upload/download rows and failed batch expose working retry actions',
    (tester) async {
      late _Uploads uploads;
      final downloads = _Downloads();
      final container = ProviderContainer(
        overrides: [
          configProvider.overrideWith((ref) => _Config()),
          downloadPathServiceProvider.overrideWithValue(_Paths()),
          uploadQueueProvider.overrideWith((ref) => uploads = _Uploads(ref)),
          downloadStateProvider.overrideWith((ref) => downloads),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const TransferQueueScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('retry-upload-u')));
      await tester.tap(find.byKey(const ValueKey('retry-upload-u')));
      await tester.ensureVisible(
        find.byKey(const ValueKey('retry-download-d')),
      );
      await tester.tap(find.byKey(const ValueKey('retry-download-d')));
      await tester.tap(find.byKey(const ValueKey('transfer-retry-failed')));
      expect(uploads.retries, ['u', null]);
      expect(downloads.retries, ['d', null]);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
