import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../services/android_update_manifest.dart';

/// Offer one in-app consent prompt; the Android system installer remains final authority.
class AndroidUpdatePrompt extends StatelessWidget {
  const AndroidUpdatePrompt({super.key, required this.manifest});

  final AndroidUpdateManifest manifest;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(l10n.windowsUpdateReadyTitle(manifest.version)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (manifest.notes.isNotEmpty) ...[
              Text(l10n.windowsUpdateNotes(manifest.notes)),
              const SizedBox(height: 16),
            ],
            Text(l10n.androidUpdateInstallConfirm),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.windowsUpdateLater),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(l10n.androidUpdateInstall),
        ),
      ],
    );
  }
}
