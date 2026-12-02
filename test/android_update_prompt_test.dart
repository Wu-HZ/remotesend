import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/l10n/app_localizations.dart';
import 'package:remote_send/services/android_update_manifest.dart';
import 'package:remote_send/widgets/android_update_prompt.dart';

void main() {
  testWidgets('only explicit consent opens the system installer', (
    tester,
  ) async {
    final update = AndroidUpdateManifest(
      version: '1.2.0.11',
      versionCode: 11,
      uri: Uri.parse(
        'https://example.org/updates/remotesend/android/remote_send.apk',
      ),
      sha256: 'a' * 64,
      size: 3,
      notes: 'update details',
    );
    final choices = <bool?>[];
    Future<void> show() async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () async {
                  final result = await showDialog<bool>(
                    context: context,
                    builder: (_) => AndroidUpdatePrompt(manifest: update),
                  );
                  choices.add(result);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    await show();
    expect(find.textContaining('系统安装器'), findsWidgets);
    expect(find.textContaining('update details'), findsOneWidget);
    await tester.tap(find.text('稍后'));
    await tester.pumpAndSettle();
    expect(find.byType(AndroidUpdatePrompt), findsNothing);
    expect(choices, [false]);
    await show();
    await tester.tap(find.text('打开系统安装器').last);
    await tester.pumpAndSettle();
    expect(find.byType(AndroidUpdatePrompt), findsNothing);
    expect(choices, [false, true]);
  });
}
