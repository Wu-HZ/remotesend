// Real runner shutdown probe. Does not load RemoteSend configuration, open the
// upload API, read clipboard text, or touch the user's encrypted sync vault.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/window_manager.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final mode = args.contains('--close') ? 'close' : 'destroy';
  final marker = File(
    p.join(p.dirname(Platform.resolvedExecutable), 'exit-probe.json'),
  );
  await marker.writeAsString(
    jsonEncode({'pid': pid, 'mode': mode, 'phase': 'starting'}),
  );
  await windowManager.ensureInitialized();
  runApp(
    const MaterialApp(
      home: Scaffold(
        body: Center(child: Text('Isolated Windows shutdown test')),
      ),
    ),
  );
  await windowManager.setTitle('RemoteSend isolated shutdown test');
  await windowManager.setPreventClose(false);
  Timer? poll;
  if (args.contains('--bridge-poll')) {
    poll = Timer.periodic(const Duration(milliseconds: 30), (_) {
      // Exercise native channel traffic without reading any clipboard contents.
      unawaited(
        const MethodChannel('remote_send/clipboard_sync')
            .invokeMethod<bool>('locked')
            .then<void>((_) {}, onError: (Object _) {}),
      );
    });
  }
  await Future<void>.delayed(const Duration(milliseconds: 1200));
  await marker.writeAsString(
    jsonEncode({'pid': pid, 'mode': mode, 'phase': 'requesting-exit'}),
  );
  if (mode == 'close') {
    await windowManager.close();
  } else {
    await windowManager.destroy();
  }
  poll?.cancel();
}
