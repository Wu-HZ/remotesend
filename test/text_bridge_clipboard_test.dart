import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_send/l10n/app_localizations.dart';
import 'package:remote_send/models/server_config.dart';
import 'package:remote_send/models/server_endpoint.dart';
import 'package:remote_send/providers/text_endpoint_provider.dart';
import 'package:remote_send/providers/config_provider.dart';
import 'package:remote_send/providers/clipboard_sync_provider.dart';
import 'package:remote_send/providers/message_history_provider.dart';
import 'package:remote_send/providers/webdav_provider.dart';
import 'package:remote_send/screens/text_bridge_screen.dart';
import 'package:remote_send/services/text_clipboard_service.dart';
import 'package:remote_send/services/webdav_service.dart';

class _Clipboard extends TextClipboardService {
  String text = 'old clipboard';

  @override
  Future<String?> readText() async => text;
}

class _History extends MessageHistoryNotifier {
  _History(Ref ref) : super(WebDavService(), ref);
  final sent = <String>[];
  bool result = true;
  Completer<bool>? gate;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> sendMessage(String content) async {
    sent.add(content);
    return gate == null ? result : await gate!.future;
  }
}

class _Connection extends ConnectionNotifier {
  _Connection() : super(WebDavService()) {
    state = const ConnectionStatus(state: WebDavConnectionState.connected);
  }
}

final _active = StateProvider<bool>((ref) => true);
final _globalSync = StateProvider<bool>((ref) => false);
final _server = StateProvider<ServerConfig?>((ref) => null);
const _toggle = ValueKey('clipboard-auto-send-toggle');
const _tick = Duration(milliseconds: 500);

Future<ProviderContainer> _mount(
  WidgetTester tester,
  _Clipboard clipboard, {
  bool configured = true,
}) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        clipboardSyncEnabledProvider.overrideWith(
          (ref) => ref.watch(_globalSync),
        ),
        isTextConfiguredProvider.overrideWithValue(configured),
        activeTextServerProvider.overrideWith((ref) => ref.watch(_server)),
        activeTextEndpointProvider.overrideWith(
          (ref) => WebDavEndpoint(
            ref.watch(_server) ??
                ServerConfig.create(
                  name: 'test',
                  serverUrl: 'https://example.invalid',
                  username: 'u',
                  password: 'p',
                ),
          ),
        ),
        textClipboardServiceProvider.overrideWithValue(clipboard),
        textConnectionStatusProvider.overrideWith((ref) => _Connection()),
        messageHistoryProvider.overrideWith((ref) => _History(ref)),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Consumer(
          builder: (context, ref, child) =>
              TextBridgeScreen(isActive: ref.watch(_active)),
        ),
      ),
    ),
  );
  await tester.pump();
  return ProviderScope.containerOf(
    tester.element(find.byType(TextBridgeScreen)),
  );
}

void main() {
  testWidgets('F01 failed WebDAV send retains the original draft', (
    tester,
  ) async {
    final container = await _mount(tester, _Clipboard());
    final history = container.read(messageHistoryProvider.notifier) as _History;
    history.result = false;
    await tester.enterText(find.byType(TextField), '  keep failed draft  ');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('webdav-text-send')));
    await tester.pump();
    expect(history.sent, ['keep failed draft']);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '  keep failed draft  ',
    );
    await tester.pumpWidget(const SizedBox());
  });
  for (final edited in [false, true]) {
    testWidgets(
      'F01 successful WebDAV send clears only its own unchanged draft (edited=$edited)',
      (tester) async {
        final container = await _mount(tester, _Clipboard());
        final history =
            container.read(messageHistoryProvider.notifier) as _History;
        history.gate = Completer<bool>();
        await tester.enterText(find.byType(TextField), 'original draft');
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('webdav-text-send')));
        await tester.pump();
        expect(history.sent, ['original draft']);
        if (edited) {
          await tester.enterText(find.byType(TextField), 'next draft');
        }
        history.gate!.complete(true);
        await tester.pump();
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          edited ? 'next draft' : '',
        );
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'global sync stops and excludes temporary auto-send without resuming it later',
    (tester) async {
      final clipboard = _Clipboard();
      final container = await _mount(tester, clipboard);
      await tester.tap(find.byKey(_toggle));
      await tester.pump();
      expect(tester.widget<IconButton>(find.byKey(_toggle)).isSelected, isTrue);
      container.read(_globalSync.notifier).state = true;
      await tester.pump();
      final button = tester.widget<IconButton>(find.byKey(_toggle));
      expect(button.isSelected, isFalse);
      expect(button.onPressed, isNull);
      clipboard.text = 'global only';
      await tester.pump(_tick);
      expect(
        (container.read(messageHistoryProvider.notifier) as _History).sent,
        isEmpty,
      );
      container.read(_globalSync.notifier).state = false;
      await tester.pump();
      expect(
        tester.widget<IconButton>(find.byKey(_toggle)).isSelected,
        isFalse,
      );
      expect(
        tester.widget<IconButton>(find.byKey(_toggle)).onPressed,
        isNotNull,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'toggle sends new copies, preserves drafts and can stop immediately',
    (tester) async {
      final clipboard = _Clipboard();
      final container = await _mount(tester, clipboard);
      final history =
          container.read(messageHistoryProvider.notifier) as _History;
      expect(
        tester.widget<IconButton>(find.byKey(_toggle)).isSelected,
        isFalse,
      );
      await tester.enterText(find.byType(TextField), 'keep this draft');
      await tester.tap(find.byKey(_toggle));
      await tester.pump();
      expect(tester.widget<IconButton>(find.byKey(_toggle)).isSelected, isTrue);
      expect(find.text('Auto-sending · Click to stop'), findsOneWidget);
      await tester.pump(_tick);
      expect(history.sent, isEmpty);
      clipboard.text = 'copied externally';
      await tester.pump(_tick);
      expect(history.sent, ['copied externally']);
      expect(find.text('keep this draft'), findsOneWidget);
      await tester.tap(find.byKey(_toggle));
      await tester.pump();
      clipboard.text = 'not sent';
      await tester.pump(_tick);
      expect(history.sent, ['copied externally']);
      expect(
        tester.widget<IconButton>(find.byKey(_toggle)).isSelected,
        isFalse,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('leaving the text tab stops and returning does not re-enable', (
    tester,
  ) async {
    final clipboard = _Clipboard();
    final container = await _mount(tester, clipboard);
    await tester.tap(find.byKey(_toggle));
    await tester.pump();
    container.read(_active.notifier).state = false;
    await tester.pump();
    expect(tester.widget<IconButton>(find.byKey(_toggle)).isSelected, isFalse);
    clipboard.text = 'other tab';
    await tester.pump(_tick);
    container.read(_active.notifier).state = true;
    await tester.pump();
    expect(tester.widget<IconButton>(find.byKey(_toggle)).isSelected, isFalse);
    expect(
      (container.read(messageHistoryProvider.notifier) as _History).sent,
      isEmpty,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('disconnecting stops the session', (tester) async {
    final container = await _mount(tester, _Clipboard());
    await tester.tap(find.byKey(_toggle));
    await tester.pump();
    container.read(textConnectionStatusProvider.notifier).reset();
    await tester.pump();
    expect(tester.widget<IconButton>(find.byKey(_toggle)).isSelected, isFalse);
    expect(tester.widget<IconButton>(find.byKey(_toggle)).onPressed, isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'switching servers stops the session instead of changing its destination',
    (tester) async {
      final container = await _mount(tester, _Clipboard());
      await tester.tap(find.byKey(_toggle));
      await tester.pump();
      container.read(_server.notifier).state = ServerConfig.create(
        name: 'Other server',
        serverUrl: 'https://example.com',
        username: 'user',
        password: 'password',
      );
      await tester.pump();
      expect(
        tester.widget<IconButton>(find.byKey(_toggle)).isSelected,
        isFalse,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('expanded text editor fills the window and preserves the draft', (
    tester,
  ) async {
    final clipboard = _Clipboard();
    await _mount(tester, clipboard);
    final normalField = find.byKey(const ValueKey('webdav-text-input'));
    await tester.enterText(normalField, 'first draft');
    await tester.tap(find.byKey(const ValueKey('text-editor-expand')));
    await tester.pumpAndSettle();

    expect(normalField, findsNothing);
    expect(find.byType(Dialog), findsOneWidget);
    final expandedField = find.byKey(
      const ValueKey('expanded-webdav-text-editor'),
    );
    expect(expandedField, findsOneWidget);
    final editor = tester.widget<TextField>(expandedField);
    expect(editor.expands, isTrue);
    expect(editor.maxLines, isNull);
    expect(editor.focusNode!.hasFocus, isTrue);
    expect(tester.getSize(expandedField).height, greaterThan(400));

    const editedText = 'A longer draft with multiple lines\nand edits';
    await tester.enterText(expandedField, editedText);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('text-editor-restore')));
    await tester.pumpAndSettle();

    expect(normalField, findsOneWidget);
    expect(tester.widget<TextField>(normalField).controller!.text, editedText);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('expanded editor can send the edited text', (tester) async {
    final container = await _mount(tester, _Clipboard());
    final history = container.read(messageHistoryProvider.notifier) as _History;
    await tester.tap(find.byKey(const ValueKey('text-editor-expand')));
    await tester.pumpAndSettle();
    final expandedField = find.byKey(
      const ValueKey('expanded-webdav-text-editor'),
    );
    await tester.enterText(expandedField, 'long message from full editor');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('expanded-text-send')));
    await tester.pumpAndSettle();

    expect(history.sent, ['long message from full editor']);
    expect(tester.widget<TextField>(expandedField).controller!.text, isEmpty);
    await tester.tap(find.byKey(const ValueKey('text-editor-restore')));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the additional control fits a narrow phone screen', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // Isolate the input controls from the pre-existing connected app-bar layout.
    await _mount(tester, _Clipboard(), configured: false);
    expect(find.byKey(_toggle), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
