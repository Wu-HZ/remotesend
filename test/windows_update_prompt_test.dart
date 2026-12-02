import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/l10n/app_localizations.dart';
import 'package:remote_send/services/windows_update_manifest.dart';
import 'package:remote_send/widgets/windows_update_prompt.dart';

void main() {
  final manifest = WindowsUpdateManifest(
    version: '1.2.0.9',
    uri: Uri.parse('https://example.org/updates/remotesend/remote_send.zip'),
    sha256: 'abc',
    size: 123,
    notes: 'Safe signed update',
  );

  for (final choice in <bool>[false, true]) {
    testWidgets('only ${choice ? 'consent' : 'later'} starts installation', (
      tester,
    ) async {
      bool? response;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [AppLocalizations.delegate],
          supportedLocales: const [Locale('en'), Locale('zh')],
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => response = await showDialog<bool>(
                  context: context,
                  builder: (_) => WindowsUpdatePrompt(manifest: manifest),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Update 1.2.0.9 is ready'), findsOneWidget);
      expect(find.textContaining('Safe signed update'), findsOneWidget);
      expect(response, isNull);
      await tester.tap(find.text(choice ? 'Install and restart' : 'Later'));
      await tester.pumpAndSettle();
      expect(response, choice);
    });
  }
}
