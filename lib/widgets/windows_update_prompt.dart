import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../services/windows_update_manifest.dart';

/// A single explicit consent prompt for a verified, staged Windows update.
class WindowsUpdatePrompt extends StatelessWidget {
  const WindowsUpdatePrompt({super.key, required this.manifest});

  final WindowsUpdateManifest manifest;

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
            Text(l10n.windowsUpdateInstallConfirm),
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
          child: Text(l10n.windowsUpdateInstall),
        ),
      ],
    );
  }
}
