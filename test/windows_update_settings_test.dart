import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/l10n/app_localizations.dart';
import 'package:remote_send/models/app_config.dart';
import 'package:remote_send/providers/config_provider.dart';
import 'package:remote_send/screens/settings_screen.dart';
import 'package:remote_send/services/config_service.dart';

class _Config extends ConfigNotifier {
  _Config() : super(ConfigService()) {
    state = AsyncData(AppConfig());
  }
  AppConfig get config => state.valueOrNull!;
  @override
  Future<bool> updateConfig(AppConfig value) async {
    state = AsyncData(value);
    return true;
  }
}

void main() {
  testWidgets(
    'Windows can disable and re-enable background verified downloads',
    (tester) async {
      if (!Platform.isWindows) return;
      final config = _Config();
      tester.view.physicalSize = const Size(620, 2100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [configProvider.overrideWith((ref) => config)],
          child: const MaterialApp(
            locale: Locale('zh'),
            supportedLocales: [Locale('en'), Locale('zh')],
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: SettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final toggle = find.widgetWithText(SwitchListTile, '自动下载已校验的更新');
      expect(toggle, findsOneWidget);
      expect(config.config.windowsAutoDownloadUpdates, isTrue);
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(config.config.windowsAutoDownloadUpdates, isFalse);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(config.config.windowsAutoDownloadUpdates, isTrue);
    },
  );
}
