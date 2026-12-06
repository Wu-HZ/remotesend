import 'dart:io';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../l10n/app_localizations.dart';
import '../models/app_config.dart';
import '../models/gotify_models.dart';
import '../models/server_config.dart';
import '../models/server_endpoint.dart';
import '../providers/text_endpoint_provider.dart';
import '../providers/root_clipboard_provider.dart';
import '../providers/config_provider.dart';
import '../providers/local_upload_api_provider.dart';
import '../providers/download_path_provider.dart';
import '../providers/gotify_coordinator_provider.dart';
import '../providers/gotify_provider.dart';
import '../providers/webdav_provider.dart';
import '../providers/windows_update_provider.dart';
import '../providers/android_update_provider.dart';
import '../services/windows_update_service.dart';
import '../services/android_update_service.dart';
import '../widgets/android_update_prompt.dart';
import '../services/android_folder_opener_service.dart';
import '../services/download_path_service.dart';
import '../services/gotify_service.dart';
import '../services/webdav_service.dart';
import '../services/local_upload_api_server.dart';
import 'changelog_page.dart';
import 'root_clipboard_screen.dart';
import 'clipboard_sync_screen.dart';
import 'clipboard_sync_history_screen.dart';

/// Settings screen with Connection, General, Download, and Others sections.
enum _DownloadLocationMode { system, portable, custom }

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _isSaving = false;
  bool _apiSaving = false;

  late final Future<PackageInfo> _packageInfo;
  late final Future<String> _systemDownloadsPath;
  late final Future<String>? _portableDownloadsPath;

  bool get _supportsPortableDownloads =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  @override
  void initState() {
    super.initState();
    _packageInfo = PackageInfo.fromPlatform();
    final paths = ref.read(downloadPathServiceProvider);
    _systemDownloadsPath = paths.rootPath('');
    _portableDownloadsPath = _supportsPortableDownloads
        ? paths.rootPath(DownloadPathService.portableDownloadsLocation)
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Center(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      l10n.settings,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ),
                // Connection Section
                _buildConnectionSection(l10n),
                const SizedBox(height: 24),

                // Gotify Section
                _buildGotifySection(l10n),
                const SizedBox(height: 24),

                // General Section
                _buildGeneralSection(l10n),
                const SizedBox(height: 24),

                // Download Section
                _buildDownloadSection(l10n),
                const SizedBox(height: 24),

                // Transfer Section
                _buildTransferSection(l10n),
                const SizedBox(height: 24),

                if (_supportsPortableDownloads) ...[
                  _buildLocalUploadApiSection(l10n),
                  const SizedBox(height: 24),
                ],

                if (Platform.isWindows) ...[
                  _buildWindowsUpdateSection(l10n),
                  const SizedBox(height: 24),
                ] else if (Platform.isAndroid) ...[
                  _buildAndroidUpdateSection(l10n),
                  const SizedBox(height: 24),
                ],

                // Data Section
                _buildDataSection(l10n),
                const SizedBox(height: 24),

                // Others Section
                _buildOthersSection(l10n),
                const SizedBox(height: 32),

                // Footer: Logo + App Name
                const SizedBox(height: 24),
                Center(
                  child: ColorFiltered(
                    colorFilter: ColorFilter.mode(
                      Theme.of(context).colorScheme.primary,
                      BlendMode.srcIn,
                    ),
                    child: Image.asset(
                      'assets/logo_tint.png',
                      width: 160,
                      height: 160,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Center(
                  child: Text(
                    'RemoteSend',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 4),
                FutureBuilder<PackageInfo>(
                  future: _packageInfo,
                  builder: (context, snapshot) => Center(
                    child: Text(
                      snapshot.hasData
                          ? 'Version: ${snapshot.data!.version}+${snapshot.data!.buildNumber}'
                          : 'Version: …',
                      style: Theme.of(context).textTheme.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                Center(
                  child: Text(
                    '© ${DateTime.now().year} Wu-HZ',
                    style: Theme.of(context).textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                ),
                Center(
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.onSurface,
                    ),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const ChangelogPage(),
                        ),
                      );
                    },
                    icon: const Icon(Icons.history, size: 16),
                    label: Text(l10n.changelog),
                  ),
                ),
                const SizedBox(height: 80),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAndroidUpdateSection(AppLocalizations l10n) {
    final update = ref.watch(androidUpdateProvider);
    final config = ref.watch(configProvider).valueOrNull;
    final configured = config?.androidUpdateManifestUrl ?? '';
    final source = configured.isEmpty
        ? androidUpdateManifestUrls.first
        : configured;
    final busy =
        update.phase == AndroidUpdatePhase.checking ||
        update.phase == AndroidUpdatePhase.downloading ||
        update.phase == AndroidUpdatePhase.installing;
    return _SettingsSection(
      title: l10n.androidUpdateTitle,
      icon: Icons.system_update,
      children: [
        ListTile(
          title: Text(
            l10n.windowsUpdateCurrent(
              update.currentVersion.isEmpty ? '…' : update.currentVersion,
            ),
          ),
          subtitle: Text(l10n.windowsUpdateSource(Uri.parse(source).host)),
          trailing: IconButton(
            tooltip: l10n.windowsUpdateEditSource,
            onPressed: busy
                ? null
                : () =>
                      _editWindowsUpdateSource(l10n, configured, android: true),
            icon: const Icon(Icons.edit_outlined),
          ),
        ),
        SwitchListTile(
          title: Text(l10n.windowsUpdateAutoDownload),
          subtitle: Text(l10n.windowsUpdateAutoDownloadDescription),
          value: config?.androidAutoDownloadUpdates ?? true,
          onChanged: config == null
              ? null
              : (enabled) async {
                  final saved = await ref
                      .read(configProvider.notifier)
                      .updateConfig(
                        config.copyWith(androidAutoDownloadUpdates: enabled),
                      );
                  if (saved &&
                      enabled &&
                      mounted &&
                      ref.read(androidUpdateProvider).phase ==
                          AndroidUpdatePhase.available) {
                    await ref.read(androidUpdateProvider.notifier).download();
                  }
                },
        ),
        if (update.lastChecked != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              l10n.windowsUpdateLastChecked(
                update.lastChecked!.toLocal().toString().split('.').first,
              ),
            ),
          ),
        if (update.message.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              update.message,
              style: TextStyle(
                color: update.phase == AndroidUpdatePhase.failed
                    ? Theme.of(context).colorScheme.error
                    : null,
              ),
            ),
          ),
        if (update.manifest != null && update.manifest!.notes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(l10n.windowsUpdateNotes(update.manifest!.notes)),
          ),
        if (update.phase == AndroidUpdatePhase.downloading)
          Padding(
            padding: const EdgeInsets.all(16),
            child: LinearProgressIndicator(value: update.progress),
          ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: busy
                    ? null
                    : () => ref
                          .read(androidUpdateProvider.notifier)
                          .check(manual: true),
                icon: const Icon(Icons.refresh),
                label: Text(l10n.windowsUpdateCheck),
              ),
              if (update.phase == AndroidUpdatePhase.available)
                FilledButton.icon(
                  onPressed: () =>
                      ref.read(androidUpdateProvider.notifier).download(),
                  icon: const Icon(Icons.download),
                  label: Text(l10n.windowsUpdateDownload),
                ),
              if (update.phase == AndroidUpdatePhase.ready &&
                  update.manifest != null)
                FilledButton.icon(
                  onPressed: () async {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (_) =>
                          AndroidUpdatePrompt(manifest: update.manifest!),
                    );
                    if (confirmed == true && mounted) {
                      await ref.read(androidUpdateProvider.notifier).install();
                    }
                  },
                  icon: const Icon(Icons.system_update_alt),
                  label: Text(l10n.androidUpdateInstall),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildWindowsUpdateSection(AppLocalizations l10n) {
    final update = ref.watch(windowsUpdateProvider);
    final config = ref.watch(configProvider).valueOrNull;
    final configured = config?.windowsUpdateManifestUrl ?? '';
    final source = configured.isEmpty
        ? windowsUpdateManifestUrls.first
        : configured;
    final busy =
        update.phase == WindowsUpdatePhase.checking ||
        update.phase == WindowsUpdatePhase.downloading ||
        update.phase == WindowsUpdatePhase.installing;
    return _SettingsSection(
      title: l10n.windowsUpdateTitle,
      icon: Icons.system_update,
      children: [
        ListTile(
          title: Text(
            l10n.windowsUpdateCurrent(
              update.currentVersion.isEmpty ? '…' : update.currentVersion,
            ),
          ),
          subtitle: Text(l10n.windowsUpdateSource(Uri.parse(source).host)),
          trailing: IconButton(
            tooltip: l10n.windowsUpdateEditSource,
            onPressed: busy
                ? null
                : () => _editWindowsUpdateSource(l10n, configured),
            icon: const Icon(Icons.edit_outlined),
          ),
        ),
        SwitchListTile(
          title: Text(l10n.windowsUpdateAutoDownload),
          subtitle: Text(l10n.windowsUpdateAutoDownloadDescription),
          value: config?.windowsAutoDownloadUpdates ?? true,
          onChanged: config == null
              ? null
              : (enabled) async {
                  final saved = await ref
                      .read(configProvider.notifier)
                      .updateConfig(
                        config.copyWith(windowsAutoDownloadUpdates: enabled),
                      );
                  if (saved &&
                      enabled &&
                      mounted &&
                      ref.read(windowsUpdateProvider).phase ==
                          WindowsUpdatePhase.available) {
                    await ref.read(windowsUpdateProvider.notifier).download();
                  }
                },
        ),
        if (update.lastChecked != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              l10n.windowsUpdateLastChecked(
                update.lastChecked!.toLocal().toString().split('.').first,
              ),
            ),
          ),
        if (update.installResult.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              update.installResult,
              style: TextStyle(
                color: update.installFailed
                    ? Theme.of(context).colorScheme.error
                    : null,
              ),
            ),
          ),
        if (update.message.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              update.message,
              style: TextStyle(
                color: update.phase == WindowsUpdatePhase.failed
                    ? Theme.of(context).colorScheme.error
                    : null,
              ),
            ),
          ),
        if (update.manifest != null && update.manifest!.notes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(l10n.windowsUpdateNotes(update.manifest!.notes)),
          ),
        if (update.phase == WindowsUpdatePhase.downloading)
          Padding(
            padding: const EdgeInsets.all(16),
            child: LinearProgressIndicator(value: update.progress),
          ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: busy
                    ? null
                    : () => ref
                          .read(windowsUpdateProvider.notifier)
                          .check(manual: true),
                icon: const Icon(Icons.refresh),
                label: Text(l10n.windowsUpdateCheck),
              ),
              if (update.phase == WindowsUpdatePhase.available)
                FilledButton.icon(
                  onPressed: () =>
                      ref.read(windowsUpdateProvider.notifier).download(),
                  icon: const Icon(Icons.download),
                  label: Text(l10n.windowsUpdateDownload),
                ),
              if (update.phase == WindowsUpdatePhase.ready)
                FilledButton.icon(
                  onPressed: () async {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (dialogContext) => AlertDialog(
                        title: Text(l10n.windowsUpdateInstall),
                        content: Text(l10n.windowsUpdateInstallConfirm),
                        actions: [
                          TextButton(
                            onPressed: () =>
                                Navigator.pop(dialogContext, false),
                            child: Text(l10n.cancel),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(dialogContext, true),
                            child: Text(l10n.windowsUpdateInstall),
                          ),
                        ],
                      ),
                    );
                    if (confirmed == true && mounted) {
                      await ref.read(windowsUpdateProvider.notifier).install();
                    }
                  },
                  icon: const Icon(Icons.system_update_alt),
                  label: Text(l10n.windowsUpdateInstall),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _editWindowsUpdateSource(
    AppLocalizations l10n,
    String current, {
    bool android = false,
  }) async {
    var value = current;
    String? error;
    final chosen = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(l10n.windowsUpdateEditSource),
          content: TextFormField(
            initialValue: current,
            onChanged: (text) => value = text.trim(),
            decoration: InputDecoration(
              hintText: l10n.windowsUpdateSourceHint,
              errorText: error,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(l10n.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, ''),
              child: Text(l10n.windowsUpdateResetSource),
            ),
            FilledButton(
              onPressed: () {
                final uri = Uri.tryParse(value);
                if (value.isNotEmpty &&
                    (uri == null ||
                        uri.scheme != 'https' ||
                        uri.userInfo.isNotEmpty ||
                        uri.hasQuery ||
                        uri.hasFragment ||
                        !uri.path.endsWith(
                          android
                              ? '/updates/remotesend/android/app-update.json'
                              : '/updates/remotesend/app-update.json',
                        ))) {
                  setDialogState(
                    () => error = android
                        ? l10n.androidUpdateInvalidSource
                        : l10n.windowsUpdateInvalidSource,
                  );
                  return;
                }
                Navigator.pop(dialogContext, value);
              },
              child: Text(l10n.save),
            ),
          ],
        ),
      ),
    );
    if (!mounted || chosen == null || chosen == current) return;
    final config = ref.read(configProvider).valueOrNull;
    if (config == null) return;
    final saved = await ref
        .read(configProvider.notifier)
        .updateConfig(
          android
              ? config.copyWith(androidUpdateManifestUrl: chosen)
              : config.copyWith(windowsUpdateManifestUrl: chosen),
        );
    if (mounted && saved) {
      if (android) {
        await ref.read(androidUpdateProvider.notifier).check(manual: true);
      } else {
        await ref.read(windowsUpdateProvider.notifier).check(manual: true);
      }
    }
  }

  // ==================== Connection Section ====================
  Widget _buildConnectionSection(AppLocalizations l10n) {
    final textConnectionStatus = ref.watch(textConnectionStatusProvider);
    final filesConnectionStatus = ref.watch(filesConnectionStatusProvider);
    final isPortableAvailable = ref.watch(portableModeAvailableProvider);
    final isPortableMode = ref.watch(isPortableModeProvider);
    final servers = ref.watch(serversListProvider);
    final textServer = ref.watch(activeTextServerProvider);
    final filesServer = ref.watch(activeFilesServerProvider);
    final config = ref.watch(configProvider).valueOrNull;
    final localName = config?.localName ?? 'Unknown';

    return _SettingsSection(
      title: l10n.sectionConnection,
      icon: Icons.cloud,
      children: [
        // Connection Status Card
        _buildConnectionStatusCard(
          l10n,
          textConnectionStatus,
          filesConnectionStatus,
          textServer,
          filesServer,
        ),
        const SizedBox(height: 16),

        // Configured Servers Section
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.configuredServers,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                l10n.longPressToEditDelete,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.outline,
                  fontSize: 11,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        ...servers.map(
          (server) => _buildServerTile(l10n, WebDavEndpoint(server)),
        ),
        if (config?.gotify.registerAsTextServer ?? false)
          _buildServerTile(l10n, GotifyTextEndpoint(config!.gotify)),

        Card(
          margin: const EdgeInsets.only(bottom: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: Theme.of(context).colorScheme.outline.withAlpha(60),
            ),
          ),
          child: InkWell(
            onTap: () => _showServerDialog(l10n),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.add,
                      size: 20,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      l10n.addServer,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),

        // Local Name Setting
        _ButtonEntry(
          label: l10n.localName,
          buttonLabel: localName,
          onTap: () => _showLocalNameDialog(l10n, localName),
        ),

        // Portable Mode (desktop only)
        // Data Location (desktop only)
        if (isPortableAvailable) ...[
          _ButtonEntry(
            label: l10n.dataLocation,
            buttonLabel: isPortableMode
                ? l10n.dataLocationPortable
                : l10n.dataLocationSystem,
            onTap: () => _showDataLocationDialog(l10n, isPortableMode),
          ),
        ],
      ],
    );
  }

  Widget _buildServerTile(AppLocalizations l10n, ServerEndpoint endpoint) {
    final config = ref.watch(configProvider).valueOrNull;
    final server = endpoint is WebDavEndpoint ? endpoint.server : null;
    final gotify = ref.watch(gotifyConfigProvider);
    final enabled = server?.enabled ?? gotify.enabled;
    final isTextServer = config?.activeTextServerId == endpoint.id;
    final isFilesServer = config?.activeFilesServerId == endpoint.id;
    final supportsFiles = endpoint.capabilities.files;

    return Card(
      key: ValueKey('server-tile-${endpoint.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onLongPress: () => _showServerActions(l10n, endpoint),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 24,
                          child: endpoint.emoji.isNotEmpty
                              ? Text(
                                  endpoint.emoji,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 18),
                                )
                              : Icon(
                                  Icons.cloud,
                                  size: 18,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            endpoint.name,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: (isTextServer || isFilesServer)
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      server?.serverUrl ?? gotify.serverUrl,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.outline,
                      ),
                    ),
                  ],
                ),
              ),
              _buildFeatureToggle(
                key: ValueKey('server-enabled-${endpoint.id}'),
                label: enabled ? l10n.enabledLabel : l10n.disabledLabel,
                isSelected: enabled,
                onTap: server != null
                    ? () => ref
                          .read(configProvider.notifier)
                          .toggleServerEnabled(endpoint.id)
                    : () => _toggleGotify(l10n, !enabled),
              ),
              const SizedBox(width: 8),
              _buildFeatureToggle(
                key: ValueKey('server-text-${endpoint.id}'),
                label: l10n.textLabel,
                isSelected: isTextServer,
                onTap: enabled
                    ? () => _setServerForFeature(endpoint.id, forText: true)
                    : null,
                enabled: enabled,
              ),
              const SizedBox(width: 4),
              _buildFeatureToggle(
                key: ValueKey('server-files-${endpoint.id}'),
                label: l10n.filesLabel,
                isSelected: isFilesServer,
                onTap: enabled && supportsFiles
                    ? () => _setServerForFeature(endpoint.id, forFiles: true)
                    : null,
                enabled: enabled && supportsFiles,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFeatureToggle({
    Key? key,
    required String label,
    required bool isSelected,
    required VoidCallback? onTap,
    bool enabled = true,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final effectiveSelected = isSelected && enabled;

    return GestureDetector(
      key: key,
      onTap: onTap,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.4,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: effectiveSelected
                ? colorScheme.primary
                : colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: effectiveSelected
                  ? colorScheme.primary
                  : colorScheme.outline.withAlpha(50),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: effectiveSelected
                  ? FontWeight.w600
                  : FontWeight.normal,
              color: effectiveSelected
                  ? colorScheme.onPrimary
                  : colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }

  void _showServerActions(AppLocalizations l10n, ServerEndpoint server) {
    showModalBottomSheet(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit),
              title: Text(l10n.edit),
              onTap: () {
                Navigator.pop(sheetContext);
                if (server is WebDavEndpoint) {
                  _showServerDialog(l10n, server: server.server);
                } else {
                  _showGotifyDialog(l10n);
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete, color: Colors.red),
              title: Text(
                l10n.delete,
                style: const TextStyle(color: Colors.red),
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                _confirmDeleteServer(l10n, server);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _setServerForFeature(
    String serverId, {
    bool forText = false,
    bool forFiles = false,
  }) async {
    setState(() => _isSaving = true);

    try {
      final success = await ref
          .read(configProvider.notifier)
          .setServerForFeature(serverId, forText: forText, forFiles: forFiles);

      if (success && mounted) {
        // Test connection for the updated service
        if (forText && serverId != gotifyTextServerId) {
          ref.read(textConnectionStatusProvider.notifier).testConnection();
        }
        if (forFiles) {
          ref.read(filesConnectionStatusProvider.notifier).testConnection();
        }
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Widget _buildConnectionStatusCard(
    AppLocalizations l10n,
    ConnectionStatus textStatus,
    ConnectionStatus filesStatus,
    ServerConfig? textServer,
    ServerConfig? filesServer,
  ) {
    final endpoint = ref.watch(activeTextEndpointProvider);
    var displayedTextStatus = textStatus;
    var textName = textServer?.name;
    if (endpoint is GotifyTextEndpoint) {
      final gotify = ref.watch(gotifyProvider);
      final configured = ref.watch(gotifyConfigProvider).isConfigured;
      displayedTextStatus = ConnectionStatus(
        state: !configured
            ? WebDavConnectionState.disconnected
            : switch (gotify.status) {
                GotifyConnectionStatus.disabled =>
                  WebDavConnectionState.disconnected,
                GotifyConnectionStatus.connecting ||
                GotifyConnectionStatus.reconnecting =>
                  WebDavConnectionState.connecting,
                GotifyConnectionStatus.connected =>
                  gotify.applicationId == null
                      ? WebDavConnectionState.connecting
                      : WebDavConnectionState.connected,
                GotifyConnectionStatus.error => WebDavConnectionState.error,
              },
      );
      textName = endpoint.name;
    }
    return Column(
      children: [
        _buildSingleConnectionStatus(
          l10n,
          l10n.textLabel,
          displayedTextStatus,
          textName,
        ),
        const SizedBox(height: 8),
        _buildSingleConnectionStatus(
          l10n,
          l10n.filesLabel,
          filesStatus,
          filesServer?.name,
        ),
      ],
    );
  }

  Widget _buildSingleConnectionStatus(
    AppLocalizations l10n,
    String label,
    ConnectionStatus status,
    String? serverName,
  ) {
    Color color;
    IconData icon;
    String text;

    switch (status.state) {
      case WebDavConnectionState.connected:
        color = Colors.green;
        icon = Icons.check_circle;
        text = serverName ?? l10n.connectionStatusConnected;
      case WebDavConnectionState.connecting:
        color = Colors.blue;
        icon = Icons.sync;
        text = l10n.connectionStatusConnecting;
      case WebDavConnectionState.error:
        color = Colors.red;
        icon = Icons.error;
        text = status.errorMessage ?? l10n.connectionStatusError;
      case WebDavConnectionState.disconnected:
        color = Colors.grey;
        icon = Icons.cloud_off;
        text = l10n.connectionStatusDisconnected;
    }

    return Container(
      key: ValueKey(
        label == l10n.textLabel
            ? 'connection-status-text'
            : 'connection-status-files',
      ),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withAlpha(20),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withAlpha(50)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: color.withAlpha(30),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: color, fontSize: 13),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  void _showLocalNameDialog(AppLocalizations l10n, String currentName) {
    final controller = TextEditingController(text: currentName);

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.localName),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.localNameDescription,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.outline,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              decoration: InputDecoration(
                labelText: l10n.localName,
                hintText: l10n.localNameHint,
                border: const OutlineInputBorder(),
              ),
              autofocus: true,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () async {
              final newName = controller.text.trim();
              if (newName.isEmpty) return;

              Navigator.pop(dialogContext);

              final config = ref.read(configProvider).valueOrNull;
              if (config != null) {
                final newConfig = config.copyWith(localName: newName);
                final success = await ref
                    .read(configProvider.notifier)
                    .updateConfig(newConfig);

                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        success ? l10n.nameUpdated : l10n.failedToSave,
                      ),
                      backgroundColor: success ? Colors.green : Colors.red,
                      duration: const Duration(seconds: 2),
                    ),
                  );
                }
              }
            },
            child: Text(l10n.save),
          ),
        ],
      ),
    );
  }

  // ==================== Gotify Section ====================
  Widget _buildGotifySection(AppLocalizations l10n) {
    final gotify = ref.watch(gotifyConfigProvider);
    final gotifyState = ref.watch(gotifyProvider);
    final coordinatorState = ref.watch(gotifyCoordinatorProvider);

    return _SettingsSection(
      title: l10n.gotifySection,
      icon: Icons.notifications_active_outlined,
      children: [
        _BooleanEntry(
          label: l10n.gotifyEnabled,
          value: gotify.enabled,
          onChanged: (value) => _toggleGotify(l10n, value),
        ),
        _ButtonEntry(
          label: l10n.gotifyConfigure,
          buttonLabel: _gotifyStatusLabel(l10n, gotifyState),
          onTap: () => _showGotifyDialog(l10n),
        ),
        _BooleanEntry(
          label: l10n.gotifyRegisterTextServer,
          value: gotify.registerAsTextServer,
          onChanged: (value) =>
              _saveGotifyConfig(gotify.copyWith(registerAsTextServer: value)),
        ),
        if (gotify.enabled)
          _ButtonEntry(
            label: l10n.gotifyTargets,
            buttonLabel: gotify.targetDeviceIds.isEmpty
                ? l10n.gotifyAllDevices
                : '${gotify.targetDeviceIds.length}',
            onTap: () => _showGotifyTargetsDialog(l10n),
          ),
        if (gotify.enabled && (Platform.isWindows || Platform.isAndroid)) ...[
          _ButtonEntry(
            label: l10n.clipboardSyncTitle,
            buttonLabel: l10n.open,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const ClipboardSyncScreen(),
              ),
            ),
          ),
          _ButtonEntry(
            label: l10n.clipboardSyncHistoryOpen,
            buttonLabel: l10n.open,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const ClipboardSyncHistoryScreen(),
              ),
            ),
          ),
        ],
        if (gotify.enabled)
          _ButtonEntry(
            label: l10n.gotifyHistoryLookback,
            buttonLabel: l10n.gotifyHistoryLookbackMinutes(
              gotify.historyLookbackMinutes,
            ),
            onTap: () => _showGotifyLookbackDialog(l10n, gotify),
          ),
        if (gotify.enabled)
          _BooleanEntry(
            label: l10n.gotifyAutoCopyText,
            value: gotify.autoCopyTextEnabled,
            onChanged: (value) =>
                _saveGotifyConfig(gotify.copyWith(autoCopyTextEnabled: value)),
          ),
        if (gotify.enabled)
          _BooleanEntry(
            label: l10n.gotifyReceiveTextInBackground,
            value: gotify.receiveTextInBackground,
            onChanged: (value) => _saveGotifyConfig(
              gotify.copyWith(receiveTextInBackground: value),
            ),
          ),
        if (gotify.enabled)
          _BooleanEntry(
            label: l10n.gotifyReceiveFilesInBackground,
            value: gotify.receiveFilesInBackground,
            onChanged: (value) => _saveGotifyConfig(
              gotify.copyWith(receiveFilesInBackground: value),
            ),
          ),
        if (gotifyState.outboxCount > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              l10n.gotifyPendingEvents(gotifyState.outboxCount),
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontSize: 12,
              ),
            ),
          ),
        if (coordinatorState.lastTextLatency case final latency?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              l10n.gotifyTextLatency(
                latency.totalMilliseconds,
                latency.webDavMilliseconds,
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (coordinatorState.lastFileLatency case final latency?)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              l10n.gotifyFileLatency(
                latency.totalMilliseconds,
                latency.webDavMilliseconds,
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }

  String _gotifyStatusLabel(AppLocalizations l10n, GotifyState state) {
    return switch (state.status) {
      GotifyConnectionStatus.disabled => l10n.gotifyStatusDisabled,
      GotifyConnectionStatus.connecting => l10n.gotifyStatusConnecting,
      GotifyConnectionStatus.connected => l10n.gotifyStatusConnected,
      GotifyConnectionStatus.reconnecting => l10n.gotifyStatusReconnecting,
      GotifyConnectionStatus.error => l10n.gotifyStatusError,
    };
  }

  Future<void> _toggleGotify(AppLocalizations l10n, bool enabled) async {
    final config = ref.read(configProvider).valueOrNull;
    if (config == null) return;
    if (enabled && !config.gotify.hasCredentials) {
      await _showGotifyDialog(l10n, enableOnSave: true);
      return;
    }
    await ref
        .read(configProvider.notifier)
        .updateConfig(
          config.copyWith(gotify: config.gotify.copyWith(enabled: enabled)),
        );
  }

  Future<void> _showGotifyDialog(
    AppLocalizations l10n, {
    bool enableOnSave = false,
  }) async {
    final config = ref.read(configProvider).valueOrNull;
    if (config == null) return;
    final current = config.gotify;
    // TextFormField owns its controller until the dialog route is fully disposed.
    // showDialog completes when pop starts, before the exit animation finishes.
    var emoji = current.emoji;
    var serverUrl = current.serverUrl;
    var appToken = current.appToken;
    var clientToken = current.clientToken;
    var testing = false;
    String? testMessage;
    var testSucceeded = false;
    var obscureAppToken = false;
    var obscureClientToken = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(l10n.gotifyConfigure),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  key: const ValueKey('gotify-server-emoji'),
                  initialValue: emoji,
                  onChanged: (value) => emoji = value,
                  decoration: InputDecoration(
                    labelText: 'Emoji',
                    prefixIcon: const Icon(Icons.emoji_emotions),
                    border: const OutlineInputBorder(),
                    helperText: l10n.emojiHint,
                    helperMaxLines: 1,
                  ),
                  maxLength: 2,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 24),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  key: const ValueKey('gotify-server-url'),
                  initialValue: serverUrl,
                  onChanged: (value) => serverUrl = value,
                  decoration: InputDecoration(
                    labelText: l10n.gotifyServerUrl,
                    hintText: l10n.gotifyServerUrlHint,
                  ),
                  keyboardType: TextInputType.url,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('gotify-app-token'),
                  initialValue: appToken,
                  onChanged: (value) => appToken = value,
                  decoration: InputDecoration(
                    labelText: l10n.gotifyAppToken,
                    suffixIcon: IconButton(
                      icon: Icon(
                        obscureAppToken
                            ? Icons.visibility
                            : Icons.visibility_off,
                      ),
                      onPressed: () => setDialogState(
                        () => obscureAppToken = !obscureAppToken,
                      ),
                    ),
                  ),
                  obscureText: obscureAppToken,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('gotify-client-token'),
                  initialValue: clientToken,
                  onChanged: (value) => clientToken = value,
                  decoration: InputDecoration(
                    labelText: l10n.gotifyClientToken,
                    suffixIcon: IconButton(
                      icon: Icon(
                        obscureClientToken
                            ? Icons.visibility
                            : Icons.visibility_off,
                      ),
                      onPressed: () => setDialogState(
                        () => obscureClientToken = !obscureClientToken,
                      ),
                    ),
                  ),
                  obscureText: obscureClientToken,
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    l10n.gotifyTokenStorageNotice,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.outline,
                    ),
                  ),
                ),
                if (testMessage != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    testMessage!,
                    style: TextStyle(
                      color: testSucceeded
                          ? Colors.green
                          : Theme.of(context).colorScheme.error,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: testing ? null : () => Navigator.pop(dialogContext),
              child: Text(l10n.cancel),
            ),
            TextButton(
              onPressed: testing
                  ? null
                  : () async {
                      final draft = current.copyWith(
                        enabled: true,
                        serverUrl: serverUrl.trim(),
                        appToken: appToken.trim(),
                        clientToken: clientToken.trim(),
                      );
                      if (!draft.hasCredentials) {
                        setDialogState(() {
                          testSucceeded = false;
                          testMessage = l10n.gotifyCredentialsRequired;
                        });
                        return;
                      }
                      setDialogState(() {
                        testing = true;
                        testMessage = null;
                      });
                      try {
                        await GotifyService.testConfiguration(draft);
                        setDialogState(() {
                          testing = false;
                          testSucceeded = true;
                          testMessage = l10n.gotifyTestSuccess;
                        });
                      } catch (error) {
                        setDialogState(() {
                          testing = false;
                          testSucceeded = false;
                          testMessage = l10n.gotifyTestFailed(error.toString());
                        });
                      }
                    },
              child: testing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l10n.gotifyTest),
            ),
            FilledButton(
              onPressed: testing
                  ? null
                  : () async {
                      final updated = current.copyWith(
                        enabled: enableOnSave || current.enabled,
                        emoji: emoji.trim(),
                        serverUrl: serverUrl.trim(),
                        appToken: appToken.trim(),
                        clientToken: clientToken.trim(),
                      );
                      if (!updated.hasCredentials) {
                        setDialogState(() {
                          testSucceeded = false;
                          testMessage = l10n.gotifyCredentialsRequired;
                        });
                        return;
                      }
                      await ref
                          .read(configProvider.notifier)
                          .updateConfig(config.copyWith(gotify: updated));
                      if (dialogContext.mounted) {
                        Navigator.pop(dialogContext);
                      }
                    },
              child: Text(l10n.save),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showGotifyLookbackDialog(
    AppLocalizations l10n,
    GotifyConfig gotify,
  ) async {
    final selected = await showDialog<int>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(l10n.gotifyHistoryLookback),
        children: List.generate(5, (index) => index + 1)
            .map(
              (minutes) => SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, minutes),
                child: Row(
                  children: [
                    SizedBox(
                      width: 28,
                      child: minutes == gotify.historyLookbackMinutes
                          ? Icon(
                              Icons.check,
                              color: Theme.of(context).colorScheme.primary,
                            )
                          : null,
                    ),
                    Text(l10n.gotifyHistoryLookbackMinutes(minutes)),
                  ],
                ),
              ),
            )
            .toList(),
      ),
    );
    if (selected != null) {
      await _saveGotifyConfig(
        gotify.copyWith(historyLookbackMinutes: selected),
      );
    }
  }

  Future<void> _showGotifyTargetsDialog(AppLocalizations l10n) async {
    final config = ref.read(configProvider).valueOrNull;
    if (config == null) return;
    final devices = ref.read(gotifyProvider).sortedDevices;
    final selected = config.gotify.targetDeviceIds.toSet();
    var allDevices = selected.isEmpty;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(l10n.gotifyTargets),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l10n.gotifyAllDevices),
                  value: allDevices,
                  onChanged: (value) {
                    setDialogState(() {
                      allDevices = value ?? false;
                      if (allDevices) selected.clear();
                    });
                  },
                ),
                if (devices.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Column(
                      children: [
                        Text(l10n.gotifyNoDevices),
                        const SizedBox(height: 4),
                        Text(
                          l10n.gotifyDeviceDiscoveryHint,
                          style: Theme.of(context).textTheme.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  )
                else
                  ...devices.map(
                    (device) => CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(device.name),
                      subtitle: Text(
                        config.gotify.registerAsTextServer &&
                                !device.capabilities.contains('text_direct_v1')
                            ? '${device.platform}\n${l10n.gotifyTextCapabilityUnknown}'
                            : device.platform,
                      ),
                      value: selected.contains(device.id),
                      onChanged: (value) {
                        setDialogState(() {
                          allDevices = false;
                          if (value == true) {
                            selected.add(device.id);
                          } else {
                            selected.remove(device.id);
                          }
                        });
                      },
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () async {
                final targets = allDevices ? <String>[] : selected.toList();
                await ref
                    .read(configProvider.notifier)
                    .updateConfig(
                      config.copyWith(
                        gotify: config.gotify.copyWith(
                          targetDeviceIds: targets,
                        ),
                      ),
                    );
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              },
              child: Text(l10n.save),
            ),
          ],
        ),
      ),
    );
  }

  // ==================== General Section ====================
  Widget _buildGeneralSection(AppLocalizations l10n) {
    final config = ref.watch(configProvider).valueOrNull;
    final themeMode = config?.themeMode ?? 'system';
    final primaryColor = config?.primaryColor ?? 0xFF009688;
    final useDynamicColor = config?.useDynamicColor ?? true;
    final startPage = config?.startPage ?? AppConfig.startPageText;
    final chatOwnLeft = config?.chatOwnMessageLeft ?? false;

    String themeModeText;
    switch (themeMode) {
      case 'light':
        themeModeText = l10n.themeLight;
      case 'dark':
        themeModeText = l10n.themeDark;
      default:
        themeModeText = l10n.themeSystem;
    }

    return _SettingsSection(
      title: l10n.sectionGeneral,
      icon: Icons.tune,
      children: [
        _ButtonEntry(
          label: l10n.theme,
          buttonLabel: themeModeText,
          onTap: () => _showThemeDialog(l10n),
        ),
        _BooleanEntry(
          label: l10n.dynamicColor,
          value: useDynamicColor,
          onChanged: (value) => _saveDynamicColor(value),
        ),
        _ButtonEntry(
          label: l10n.color,
          buttonLabel: useDynamicColor
              ? l10n.usingSystemColor
              : _getColorName(l10n, primaryColor),
          enabled: !useDynamicColor,
          onTap: () => _showColorPicker(l10n),
        ),
        _ButtonEntry(
          label: l10n.language,
          buttonLabel: _getLanguageName(l10n, config?.locale ?? 'system'),
          onTap: () => _showLanguageDialog(l10n),
        ),
        _ButtonEntry(
          label: l10n.startPage,
          buttonLabel: startPage == AppConfig.startPageFiles
              ? l10n.startPageFiles
              : l10n.startPageText,
          onTap: () => _showStartPageDialog(l10n, startPage),
        ),
        _BooleanEntry(
          label: l10n.chatOwnMessageLeftLabel,
          value: chatOwnLeft,
          onChanged: (value) => _saveChatOwnMessageLeft(l10n, value),
        ),
      ],
    );
  }

  Future<void> _showStartPageDialog(
    AppLocalizations l10n,
    String currentPage,
  ) async {
    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(l10n.startPage),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
              l10n.startPageDescription,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          for (final option in [
            (AppConfig.startPageText, l10n.startPageText),
            (AppConfig.startPageFiles, l10n.startPageFiles),
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, option.$1),
              child: Row(
                children: [
                  SizedBox(
                    width: 28,
                    child: option.$1 == currentPage
                        ? Icon(
                            Icons.check,
                            color: Theme.of(context).colorScheme.primary,
                          )
                        : null,
                  ),
                  Text(option.$2),
                ],
              ),
            ),
        ],
      ),
    );
    if (selected == null) return;
    final currentConfig = ref.read(configProvider).valueOrNull;
    if (currentConfig == null || currentConfig.startPage == selected) return;
    await ref
        .read(configProvider.notifier)
        .updateConfig(currentConfig.copyWith(startPage: selected));
  }

  String _getLanguageName(AppLocalizations l10n, String locale) {
    switch (locale) {
      case 'en':
        return l10n.languageEnglish;
      case 'zh':
        return l10n.languageChinese;
      default:
        return l10n.themeSystem;
    }
  }

  String _getColorName(AppLocalizations l10n, int colorValue) {
    final colorNames = {
      0xFF2196F3: l10n.colorBlue,
      0xFFF44336: l10n.colorRed,
      0xFF4CAF50: l10n.colorGreen,
      0xFFFF9800: l10n.colorOrange,
      0xFF9C27B0: l10n.colorPurple,
      0xFF00BCD4: l10n.colorCyan,
      0xFFE91E63: l10n.colorPink,
      0xFF009688: l10n.colorTeal,
      0xFF3F51B5: l10n.colorIndigo,
      0xFFFFEB3B: l10n.colorYellow,
      0xFF795548: l10n.colorBrown,
      0xFF607D8B: l10n.colorBlueGrey,
    };
    return colorNames[colorValue] ?? l10n.colorCustom;
  }

  // ==================== Transfer Section ====================
  Widget _buildTransferSection(AppLocalizations l10n) {
    final dragMode =
        ref.watch(configProvider).valueOrNull?.dragMode ?? 'instant';

    return _SettingsSection(
      title: l10n.sectionTransferSetting,
      icon: Icons.swap_horiz,
      children: [
        _ButtonEntry(
          label: l10n.dragModeLabel,
          buttonLabel: dragMode == 'instant'
              ? l10n.dragModeInstant
              : l10n.dragModePending,
          onTap: () => _showDragModeDialog(l10n, dragMode),
        ),
      ],
    );
  }

  void _showDragModeDialog(AppLocalizations l10n, String currentMode) {
    showDialog(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(l10n.dragModeLabel),
        children: [
          RadioListTile<String>(
            title: Text(l10n.dragModeInstant),
            subtitle: Text(l10n.dragModeInstantDesc),
            value: 'instant',
            groupValue: currentMode,
            onChanged: (v) {
              Navigator.pop(ctx);
              _saveDragMode(l10n, v!);
            },
          ),
          RadioListTile<String>(
            title: Text(l10n.dragModePending),
            subtitle: Text(l10n.dragModePendingDesc),
            value: 'pending',
            groupValue: currentMode,
            onChanged: (v) {
              Navigator.pop(ctx);
              _saveDragMode(l10n, v!);
            },
          ),
        ],
      ),
    );
  }

  Future<void> _saveDragMode(AppLocalizations l10n, String mode) async {
    final currentConfig = ref.read(configProvider).valueOrNull;
    if (currentConfig == null) return;
    final newConfig = currentConfig.copyWith(dragMode: mode);
    await ref.read(configProvider.notifier).updateConfig(newConfig);
  }

  Future<void> _saveChatOwnMessageLeft(
    AppLocalizations l10n,
    bool value,
  ) async {
    final currentConfig = ref.read(configProvider).valueOrNull;
    if (currentConfig == null) return;
    final newConfig = currentConfig.copyWith(chatOwnMessageLeft: value);
    await ref.read(configProvider.notifier).updateConfig(newConfig);
  }

  // ==================== Local Upload API (Desktop) ====================
  Widget _buildLocalUploadApiSection(AppLocalizations l10n) {
    final config = ref.watch(configProvider).valueOrNull;
    final api = ref.watch(localUploadApiProvider);
    return _SettingsSection(
      title: l10n.localUploadApiTitle,
      icon: Icons.code,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.localUploadApiToggle),
          value: config?.localUploadApiEnabled ?? false,
          onChanged: config == null || _apiSaving
              ? null
              : (enabled) => _setLocalUploadApiEnabled(enabled),
        ),
        Text(
          l10n.localUploadApiHint,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Text(
          api.error != null
              ? l10n.localUploadApiBindFailed
              : api.running
              ? l10n.localUploadApiRunning(
                  api.port ?? LocalUploadApiServer.defaultPort,
                )
              : l10n.localUploadApiStopped,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (config?.localUploadApiToken.isNotEmpty ?? false) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(text: config!.localUploadApiToken),
                  );
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(l10n.localUploadApiCopied)),
                    );
                  }
                },
                icon: const Icon(Icons.copy),
                label: Text(l10n.localUploadApiCopyToken),
              ),
              TextButton.icon(
                onPressed: _apiSaving ? null : _rotateLocalUploadApiToken,
                icon: const Icon(Icons.refresh),
                label: Text(l10n.localUploadApiRotateToken),
              ),
            ],
          ),
          Text(
            l10n.localUploadApiTokenHint,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: 8),
      ],
    );
  }

  static String _generateLocalUploadToken() {
    final random = Random.secure();
    return base64UrlEncode(
      List<int>.generate(32, (_) => random.nextInt(256)),
    ).replaceAll('=', '');
  }

  Future<void> _setLocalUploadApiEnabled(bool enabled) async {
    final current = ref.read(configProvider).valueOrNull;
    if (current == null) return;
    setState(() => _apiSaving = true);
    final updated = current.copyWith(
      localUploadApiEnabled: enabled,
      localUploadApiToken: enabled && current.localUploadApiToken.isEmpty
          ? _generateLocalUploadToken()
          : current.localUploadApiToken,
    );
    final saved = await ref.read(configProvider.notifier).updateConfig(updated);
    if (!mounted) return;
    setState(() => _apiSaving = false);
    if (!saved) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.localUploadApiSaveFailed),
        ),
      );
    }
  }

  Future<void> _rotateLocalUploadApiToken() async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.localUploadApiRotateToken),
        content: Text(l10n.localUploadApiRotateConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.confirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final current = ref.read(configProvider).valueOrNull;
    if (current == null) return;
    setState(() => _apiSaving = true);
    final saved = await ref
        .read(configProvider.notifier)
        .updateConfig(
          current.copyWith(localUploadApiToken: _generateLocalUploadToken()),
        );
    if (!mounted) return;
    setState(() => _apiSaving = false);
    if (!saved) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.localUploadApiSaveFailed)));
    }
  }

  // ==================== Data Section ====================
  Widget _buildDataSection(AppLocalizations l10n) {
    return _SettingsSection(
      title: l10n.sectionDataSetting,
      icon: Icons.folder_open,
      children: [
        _ButtonEntry(
          label: l10n.importConfig,
          buttonLabel: l10n.selectFile,
          onTap: () => _importConfig(l10n),
        ),
        _ButtonEntry(
          label: l10n.exportConfig2,
          buttonLabel: l10n.exportButton,
          onTap: () => _exportConfig(l10n),
        ),
      ],
    );
  }

  Future<void> _importConfig(AppLocalizations l10n) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (result == null || result.files.isEmpty) return;

      final file = result.files.first;
      String content;
      if (file.path != null) {
        content = await File(file.path!).readAsString();
      } else if (file.bytes != null) {
        content = utf8.decode(file.bytes!);
      } else {
        return;
      }

      if (!mounted) return;
      final count = await ref
          .read(configProvider.notifier)
          .importFromString(content);

      if (!mounted) return;
      if (count == -2) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.failedToSave),
            backgroundColor: Colors.red,
          ),
        );
      } else if (count == -1) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.invalidConfigFile),
            backgroundColor: Colors.red,
          ),
        );
      } else if (count == 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.noServersFoundInConfig),
            backgroundColor: Colors.orange,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.importedServers(count)),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.importFailed(e)),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _exportConfig(AppLocalizations l10n) async {
    final jsonStr = ref.read(configProvider.notifier).exportToString();
    if (jsonStr == null) return;

    // Warn about plaintext passwords
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.exportConfigTitle),
        content: Text(l10n.exportConfigWarning),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.continueExport),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      if (Platform.isAndroid || Platform.isIOS) {
        // Mobile: save to temp and share
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/remotesend_config.json');
        await file.writeAsString(jsonStr);
        await Share.shareXFiles([
          XFile(file.path),
        ], subject: l10n.remoteSendConfig);
      } else {
        // Desktop: save to chosen location
        final result = await FilePicker.platform.saveFile(
          dialogTitle: l10n.configFileExported,
          fileName: 'remotesend_config.json',
          type: FileType.custom,
          allowedExtensions: ['json'],
        );
        if (result != null) {
          await File(result).writeAsString(jsonStr);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(l10n.configExported),
                backgroundColor: Colors.green,
              ),
            );
          }
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.configExportFailed(e)),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  // ==================== Download Section ====================
  Widget _buildDownloadSection(AppLocalizations l10n) {
    final gotify = ref.watch(gotifyConfigProvider);
    // The empty value means the system default. Never replace it with the
    // displayed absolute path, or moving the app would change the selection.
    final config = ref.watch(configProvider).valueOrNull;
    final location = config?.downloadLocation ?? '';
    final mode = location.isEmpty
        ? _DownloadLocationMode.system
        : location == DownloadPathService.portableDownloadsLocation
        ? _DownloadLocationMode.portable
        : _DownloadLocationMode.custom;
    return _SettingsSection(
      title: l10n.sectionDownload,
      icon: Icons.download,
      children: [
        _BooleanEntry(
          label: l10n.autoDownload,
          value: gotify.autoDownloadEnabled,
          onChanged: (value) =>
              _saveGotifyConfig(gotify.copyWith(autoDownloadEnabled: value)),
        ),
        if (gotify.autoDownloadEnabled)
          _BooleanEntry(
            label: l10n.autoDownloadWifiOnly,
            value: gotify.wifiOnly,
            onChanged: (value) =>
                _saveGotifyConfig(gotify.copyWith(wifiOnly: value)),
          ),
        if (gotify.autoDownloadEnabled)
          _ButtonEntry(
            label: l10n.autoDownloadLimit,
            buttonLabel: _formatAutoDownloadLimit(
              l10n,
              gotify.maxAutoDownloadBytes,
            ),
            onTap: () => _showAutoDownloadLimitDialog(l10n, gotify),
          ),
        _ButtonEntry(
          label: l10n.downloadLocation,
          buttonLabel: switch (mode) {
            _DownloadLocationMode.system => l10n.systemDownloadsOption,
            _DownloadLocationMode.portable => l10n.portableDownloadsOption,
            _DownloadLocationMode.custom => l10n.customDownloadsOption,
          },
          onTap: () => _showDownloadLocationDialog(l10n, location),
        ),
        if (ref.watch(androidFolderOpenerSupportedProvider))
          _ButtonEntry(
            key: const ValueKey('android-folder-opener-setting'),
            label: l10n.androidFolderOpener,
            buttonLabel: config?.androidFolderOpenerComponent.isNotEmpty == true
                ? (config!.androidFolderOpenerLabel.isNotEmpty
                      ? config.androidFolderOpenerLabel
                      : config.androidFolderOpenerComponent.split('/').first)
                : l10n.androidFolderOpenerSystem,
            enabled: config != null && !_isSaving,
            onTap: () => _showAndroidFolderOpenerDialog(l10n),
          ),
      ],
    );
  }

  Widget _downloadPathLabel(Future<String> path) => FutureBuilder<String>(
    future: path,
    builder: (context, snapshot) => Text(
      snapshot.hasError
          ? AppLocalizations.of(context)!.error(snapshot.error.toString())
          : snapshot.data ?? '…',
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    ),
  );

  void _showDownloadLocationDialog(AppLocalizations l10n, String location) {
    final mode = location.isEmpty
        ? _DownloadLocationMode.system
        : location == DownloadPathService.portableDownloadsLocation
        ? _DownloadLocationMode.portable
        : _DownloadLocationMode.custom;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(l10n.downloadLocation),
        children: [
          RadioListTile<_DownloadLocationMode>(
            key: const ValueKey('download-mode-system'),
            value: _DownloadLocationMode.system,
            groupValue: mode,
            title: Text(l10n.systemDownloadsOption),
            subtitle: _downloadPathLabel(_systemDownloadsPath),
            onChanged: (value) {
              Navigator.pop(dialogContext);
              if (value != mode) _saveDownloadLocation(l10n, '');
            },
          ),
          if (_supportsPortableDownloads)
            RadioListTile<_DownloadLocationMode>(
              key: const ValueKey('download-mode-portable'),
              value: _DownloadLocationMode.portable,
              groupValue: mode,
              title: Text(l10n.portableDownloadsOption),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _downloadPathLabel(_portableDownloadsPath!),
                  if (mode == _DownloadLocationMode.portable &&
                      !ref.read(isPortableModeProvider)) ...[
                    const SizedBox(height: 4),
                    Text(l10n.portableDownloadsHint),
                  ],
                ],
              ),
              onChanged: (value) {
                Navigator.pop(dialogContext);
                if (value != mode) {
                  _saveDownloadLocation(
                    l10n,
                    DownloadPathService.portableDownloadsLocation,
                  );
                }
              },
            ),
          RadioListTile<_DownloadLocationMode>(
            key: const ValueKey('download-mode-custom'),
            value: _DownloadLocationMode.custom,
            groupValue: mode,
            title: Text(l10n.customDownloadsOption),
            subtitle: Text(
              mode == _DownloadLocationMode.custom
                  ? location
                  : l10n.selectDownloadLocation,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            secondary: mode == _DownloadLocationMode.custom
                ? TextButton.icon(
                    onPressed: () {
                      Navigator.pop(dialogContext);
                      _pickDownloadLocation(l10n);
                    },
                    icon: const Icon(Icons.folder_open),
                    label: Text(l10n.selectDownloadLocation),
                  )
                : null,
            onChanged: (value) {
              Navigator.pop(dialogContext);
              if (value != mode) _pickDownloadLocation(l10n);
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: Text(
              l10n.downloadServerSubdirectoryNote,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showAndroidFolderOpenerDialog(AppLocalizations l10n) async {
    final config = ref.read(configProvider).valueOrNull;
    if (config == null) return;
    try {
      final directory = await ref
          .read(downloadPathServiceProvider)
          .rootPath(config.downloadLocation);
      final apps = await ref
          .read(androidFolderOpenerServiceProvider)
          .available(directory);
      if (!mounted) return;
      final selected = await showDialog<AndroidFolderOpener>(
        context: context,
        builder: (dialogContext) => SimpleDialog(
          title: Text(l10n.androidFolderOpener),
          children: [
            SimpleDialogOption(
              key: const ValueKey('android-folder-opener-system'),
              onPressed: () => Navigator.pop(
                dialogContext,
                const AndroidFolderOpener(component: '', label: ''),
              ),
              child: Row(
                children: [
                  const SizedBox(
                    width: 48,
                    child: Icon(Icons.settings_applications_outlined, size: 36),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(l10n.androidFolderOpenerSystem)),
                  if (config.androidFolderOpenerComponent.isEmpty)
                    const Icon(Icons.check),
                ],
              ),
            ),
            ...apps.map(
              (app) => SimpleDialogOption(
                key: ValueKey('android-folder-opener-${app.component}'),
                onPressed: () => Navigator.pop(dialogContext, app),
                child: Row(
                  children: [
                    SizedBox(
                      width: 48,
                      child: app.iconPng == null
                          ? const Icon(Icons.apps, size: 36)
                          : Image.memory(
                              app.iconPng!,
                              key: ValueKey(
                                'android-folder-icon-${app.component}',
                              ),
                              width: 40,
                              height: 40,
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) =>
                                  const Icon(Icons.apps, size: 36),
                            ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(app.label),
                          Text(
                            app.component.split('/').first,
                            style: Theme.of(dialogContext).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (config.androidFolderOpenerComponent == app.component)
                      const Icon(Icons.check),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Text(
                apps.isEmpty
                    ? l10n.androidFolderOpenerEmpty
                    : l10n.androidFolderOpenerHint,
                style: Theme.of(dialogContext).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      );
      if (selected == null || !mounted) return;
      final current = ref.read(configProvider).valueOrNull;
      if (current == null ||
          (current.androidFolderOpenerComponent == selected.component &&
              current.androidFolderOpenerLabel == selected.label)) {
        return;
      }
      setState(() => _isSaving = true);
      final saved = await ref
          .read(configProvider.notifier)
          .updateConfig(
            current.copyWith(
              androidFolderOpenerComponent: selected.component,
              androidFolderOpenerLabel: selected.label,
            ),
          );
      if (!mounted) return;
      setState(() => _isSaving = false);
      if (!saved) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.failedToSave)));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.error(e.toString()))));
    }
  }

  Future<void> _saveGotifyConfig(GotifyConfig gotify) async {
    final config = ref.read(configProvider).valueOrNull;
    if (config == null) return;
    final saved = await ref
        .read(configProvider.notifier)
        .updateConfig(config.copyWith(gotify: gotify));
    if (!saved && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.failedToSave)),
      );
    }
  }

  String _formatAutoDownloadLimit(AppLocalizations l10n, int bytes) {
    if (bytes <= 0) return l10n.autoDownloadUnlimited;
    if (bytes >= 1024 * 1024 * 1024) {
      return '${bytes ~/ (1024 * 1024 * 1024)} GB';
    }
    return '${bytes ~/ (1024 * 1024)} MB';
  }

  Future<void> _showAutoDownloadLimitDialog(
    AppLocalizations l10n,
    GotifyConfig gotify,
  ) async {
    const limits = [
      0,
      10 * 1024 * 1024,
      100 * 1024 * 1024,
      1024 * 1024 * 1024,
      5 * 1024 * 1024 * 1024,
    ];
    final selected = await showDialog<int>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(l10n.autoDownloadLimit),
        children: limits
            .map(
              (limit) => SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, limit),
                child: Row(
                  children: [
                    SizedBox(
                      width: 28,
                      child: limit == gotify.maxAutoDownloadBytes
                          ? Icon(
                              Icons.check,
                              color: Theme.of(context).colorScheme.primary,
                            )
                          : null,
                    ),
                    Text(_formatAutoDownloadLimit(l10n, limit)),
                  ],
                ),
              ),
            )
            .toList(),
      ),
    );
    if (selected != null) {
      await _saveGotifyConfig(gotify.copyWith(maxAutoDownloadBytes: selected));
    }
  }

  Future<void> _pickDownloadLocation(AppLocalizations l10n) async {
    try {
      final location =
          ref.read(configProvider).valueOrNull?.downloadLocation ?? '';
      var initialDirectory = await ref
          .read(downloadPathServiceProvider)
          .rootPath(location);
      if (!mounted) return;

      // Windows' folder picker throws before opening if its initial folder
      // doesn't exist. Portable Downloads may not exist until the first file
      // is downloaded, so start at the closest existing parent instead.
      while (!Directory(initialDirectory).existsSync()) {
        final parent = p.dirname(initialDirectory);
        if (parent == initialDirectory) {
          initialDirectory = '';
          break;
        }
        initialDirectory = parent;
      }
      if (!mounted) return;
      final result = await FilePicker.platform.getDirectoryPath(
        dialogTitle: l10n.selectDownloadLocation,
        initialDirectory: initialDirectory.isEmpty ? null : initialDirectory,
        lockParentWindow: Platform.isWindows,
      );
      if (result != null && mounted) {
        await _saveDownloadLocation(l10n, result);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.error(e.toString())),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _saveDownloadLocation(AppLocalizations l10n, String path) async {
    final currentConfig = ref.read(configProvider).valueOrNull;
    if (currentConfig == null) return;

    final newConfig = currentConfig.copyWith(downloadLocation: path);
    final success = await ref
        .read(configProvider.notifier)
        .updateConfig(newConfig);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            success ? l10n.downloadLocationUpdated : l10n.failedToSave,
          ),
          backgroundColor: success ? Colors.green : Colors.red,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  // ==================== Others Section ====================
  Widget _buildOthersSection(AppLocalizations l10n) {
    return _SettingsSection(
      title: l10n.sectionOthers,
      icon: Icons.more_horiz,
      children: [
        if (ref.watch(rootClipboardSupportedProvider))
          _ButtonEntry(
            label: l10n.rootClipboardTitle,
            buttonLabel: l10n.open,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const RootClipboardScreen(),
              ),
            ),
          ),
        _ButtonEntry(
          label: l10n.about,
          buttonLabel: l10n.open,
          onTap: () => _showAboutDialog(l10n),
        ),
        _ButtonEntry(
          label: l10n.sourceCode,
          buttonLabel: l10n.open,
          onTap: () => launchUrl(Uri.parse('https://${l10n.sourceCodeUrl}')),
        ),
        _ButtonEntry(
          label: l10n.donation,
          buttonLabel: l10n.open,
          onTap: () => _showComingSoon(l10n, l10n.donation),
        ),
        _ButtonEntry(
          label: l10n.privacyPolicy,
          buttonLabel: l10n.open,
          onTap: () => _showComingSoon(l10n, l10n.privacyPolicy),
        ),
      ],
    );
  }

  // ==================== Server Management Actions ====================
  void _showServerDialog(AppLocalizations l10n, {ServerConfig? server}) {
    showDialog(
      context: context,
      builder: (dialogContext) => _ServerEditDialog(
        l10n: l10n,
        server: server,
        onSave: (newServer) async {
          bool success;
          if (server == null) {
            success = await ref
                .read(configProvider.notifier)
                .addServer(newServer);
          } else {
            success = await ref
                .read(configProvider.notifier)
                .updateServer(newServer);
          }

          if (success && mounted) {
            // Test connections for servers that use this config
            final config = ref.read(configProvider).valueOrNull;
            if (config != null) {
              if (config.activeTextServerId == newServer.id) {
                ref
                    .read(textConnectionStatusProvider.notifier)
                    .testConnection();
              }
              if (config.activeFilesServerId == newServer.id) {
                ref
                    .read(filesConnectionStatusProvider.notifier)
                    .testConnection();
              }
            }
          }

          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  success
                      ? (server == null ? l10n.serverAdded : l10n.serverUpdated)
                      : l10n.failedToSaveServer,
                ),
                backgroundColor: success ? Colors.green : Colors.red,
                duration: const Duration(seconds: 2),
              ),
            );
          }
        },
      ),
    );
  }

  void _confirmDeleteServer(AppLocalizations l10n, ServerEndpoint server) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.deleteServer),
        content: Text(l10n.deleteServerConfirm(server.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(dialogContext);
              final current = ref.read(configProvider).valueOrNull;
              final notifier = ref.read(configProvider.notifier);
              final success = server is WebDavEndpoint
                  ? await notifier.deleteServer(server.id)
                  : current != null &&
                        await notifier.updateConfig(
                          current.copyWith(
                            gotify: current.gotify.copyWith(
                              registerAsTextServer: false,
                            ),
                          ),
                        );

              if (!mounted) return;

              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    success ? l10n.serverDeleted : l10n.failedToDelete,
                  ),
                  backgroundColor: success ? Colors.green : Colors.red,
                  duration: const Duration(seconds: 2),
                ),
              );

              // Test connections with new active servers (if any)
              if (success) {
                final config = ref.read(configProvider).valueOrNull;
                if (config != null) {
                  if (config.activeTextServer != null) {
                    ref
                        .read(textConnectionStatusProvider.notifier)
                        .testConnection();
                  }
                  if (config.activeFilesServer != null) {
                    ref
                        .read(filesConnectionStatusProvider.notifier)
                        .testConnection();
                  }
                }
              }
            },
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
  }

  // ==================== Other Actions ====================
  void _showDataLocationDialog(AppLocalizations l10n, bool isPortable) {
    final configService = ref.read(configServiceProvider);
    final portablePath = configService.portableConfigPath;

    showDialog(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(l10n.dataLocation),
        children: [
          RadioListTile<bool>(
            title: Text(l10n.dataLocationSystem),
            subtitle: const Text(
              'Windows: %LOCALAPPDATA%\\com.remotesend.remote_send\\shared_prefs.json',
            ),
            value: false,
            groupValue: isPortable,
            onChanged: (v) {
              Navigator.pop(ctx);
              if (v != isPortable) _saveDataLocation(l10n, v!);
            },
          ),
          RadioListTile<bool>(
            title: Text(l10n.dataLocationPortable),
            subtitle: Text(
              portablePath.isNotEmpty
                  ? portablePath
                  : l10n.portableConfigPathFallback,
            ),
            value: true,
            groupValue: isPortable,
            onChanged: (v) {
              Navigator.pop(ctx);
              if (v != isPortable) _saveDataLocation(l10n, v!);
            },
          ),
        ],
      ),
    );
  }

  Future<void> _saveDataLocation(AppLocalizations l10n, bool portable) async {
    setState(() => _isSaving = true);

    try {
      final notifier = ref.read(configProvider.notifier);
      final success = portable
          ? await notifier.enablePortableMode()
          : await notifier.disablePortableMode();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              success
                  ? (portable
                        ? l10n.portableModeEnabled
                        : l10n.portableModeDisabled)
                  : l10n.failedToChangePortableMode,
            ),
            backgroundColor: success ? Colors.green : Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _showThemeDialog(AppLocalizations l10n) {
    final config = ref.read(configProvider).valueOrNull;
    final currentTheme = config?.themeMode ?? 'system';

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.theme),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RadioListTile<String>(
              title: Text(l10n.themeSystem),
              value: 'system',
              groupValue: currentTheme,
              onChanged: (value) {
                Navigator.pop(dialogContext);
                _saveThemeMode(value!);
              },
            ),
            RadioListTile<String>(
              title: Text(l10n.themeLight),
              value: 'light',
              groupValue: currentTheme,
              onChanged: (value) {
                Navigator.pop(dialogContext);
                _saveThemeMode(value!);
              },
            ),
            RadioListTile<String>(
              title: Text(l10n.themeDark),
              value: 'dark',
              groupValue: currentTheme,
              onChanged: (value) {
                Navigator.pop(dialogContext);
                _saveThemeMode(value!);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveThemeMode(String themeMode) async {
    final currentConfig = ref.read(configProvider).valueOrNull;
    if (currentConfig == null) return;

    final newConfig = currentConfig.copyWith(themeMode: themeMode);
    await ref.read(configProvider.notifier).updateConfig(newConfig);
  }

  void _showColorPicker(AppLocalizations l10n) {
    final config = ref.read(configProvider).valueOrNull;
    final currentColor = config?.primaryColor ?? 0xFF2196F3;

    // Predefined Material colors
    final colors = [
      0xFF2196F3, // Blue
      0xFFF44336, // Red
      0xFF4CAF50, // Green
      0xFFFF9800, // Orange
      0xFF9C27B0, // Purple
      0xFF00BCD4, // Cyan
      0xFFE91E63, // Pink
      0xFF009688, // Teal
      0xFF3F51B5, // Indigo
      0xFFFFEB3B, // Yellow
      0xFF795548, // Brown
      0xFF607D8B, // Blue Grey
    ];

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.chooseColor),
        content: SizedBox(
          width: 280,
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: colors.map((colorValue) {
              final isSelected = colorValue == currentColor;
              return GestureDetector(
                onTap: () {
                  Navigator.pop(dialogContext);
                  _savePrimaryColor(colorValue);
                },
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: Color(colorValue),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isSelected
                          ? Theme.of(context).colorScheme.onSurface
                          : Colors.transparent,
                      width: 3,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Color(colorValue).withAlpha(100),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: isSelected
                      ? Icon(
                          Icons.check,
                          color: _getContrastColor(Color(colorValue)),
                        )
                      : null,
                ),
              );
            }).toList(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(l10n.cancel),
          ),
        ],
      ),
    );
  }

  Color _getContrastColor(Color color) {
    // Calculate luminance and return black or white for best contrast
    final luminance = color.computeLuminance();
    return luminance > 0.5 ? Colors.black : Colors.white;
  }

  Future<void> _savePrimaryColor(int colorValue) async {
    final currentConfig = ref.read(configProvider).valueOrNull;
    if (currentConfig == null) return;

    final newConfig = currentConfig.copyWith(primaryColor: colorValue);
    await ref.read(configProvider.notifier).updateConfig(newConfig);
  }

  Future<void> _saveDynamicColor(bool useDynamicColor) async {
    final currentConfig = ref.read(configProvider).valueOrNull;
    if (currentConfig == null) return;

    final newConfig = currentConfig.copyWith(useDynamicColor: useDynamicColor);
    await ref.read(configProvider.notifier).updateConfig(newConfig);
  }

  void _showLanguageDialog(AppLocalizations l10n) {
    final config = ref.read(configProvider).valueOrNull;
    final currentLocale = config?.locale ?? 'system';

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.language),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RadioListTile<String>(
              title: Text(l10n.themeSystem),
              value: 'system',
              groupValue: currentLocale,
              onChanged: (value) {
                Navigator.pop(dialogContext);
                _saveLocale(value!);
              },
            ),
            RadioListTile<String>(
              title: Text(l10n.languageEnglish),
              value: 'en',
              groupValue: currentLocale,
              onChanged: (value) {
                Navigator.pop(dialogContext);
                _saveLocale(value!);
              },
            ),
            RadioListTile<String>(
              title: Text(l10n.languageChinese),
              value: 'zh',
              groupValue: currentLocale,
              onChanged: (value) {
                Navigator.pop(dialogContext);
                _saveLocale(value!);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveLocale(String locale) async {
    final currentConfig = ref.read(configProvider).valueOrNull;
    if (currentConfig == null) return;

    final newConfig = currentConfig.copyWith(locale: locale);
    await ref.read(configProvider.notifier).updateConfig(newConfig);
  }

  void _showAboutDialog(AppLocalizations l10n) {
    showAboutDialog(
      context: context,
      applicationName: 'RemoteSend',
      applicationVersion: '1.1.0',
      applicationLegalese: '© ${DateTime.now().year} Wu-HZ',
      children: [const SizedBox(height: 16), Text(l10n.aboutAppDescription)],
    );
  }

  void _showComingSoon(AppLocalizations l10n, String feature) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.comingSoon(feature)),
        duration: const Duration(seconds: 2),
      ),
    );
  }
}

/// Dialog for adding/editing a server configuration.
class _ServerEditDialog extends ConsumerStatefulWidget {
  final AppLocalizations l10n;
  final ServerConfig? server;
  final Future<void> Function(ServerConfig server) onSave;

  const _ServerEditDialog({
    required this.l10n,
    this.server,
    required this.onSave,
  });

  @override
  ConsumerState<_ServerEditDialog> createState() => _ServerEditDialogState();
}

class _ServerEditDialogState extends ConsumerState<_ServerEditDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _urlController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _emojiController = TextEditingController();
  bool _obscurePassword = true;
  bool _isTesting = false;
  bool _isSaving = false;
  String? _testResult;

  @override
  void initState() {
    super.initState();
    if (widget.server != null) {
      _nameController.text = widget.server!.name;
      _urlController.text = widget.server!.serverUrl;
      _usernameController.text = widget.server!.username;
      _passwordController.text = widget.server!.password;
      _emojiController.text = widget.server!.emoji;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _urlController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _emojiController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    final isEditing = widget.server != null;

    return AlertDialog(
      title: Text(isEditing ? l10n.editServer : l10n.addServer),
      content: SizedBox(
        width: 400,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Emoji icon
                TextFormField(
                  controller: _emojiController,
                  decoration: InputDecoration(
                    labelText: 'Emoji',
                    prefixIcon: Icon(Icons.emoji_emotions),
                    border: OutlineInputBorder(),
                    helperText: l10n.emojiHint,
                    helperMaxLines: 1,
                  ),
                  maxLength: 2,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 24),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _nameController,
                  decoration: InputDecoration(
                    labelText: l10n.serverName,
                    hintText: l10n.serverNameHint,
                    prefixIcon: const Icon(Icons.label),
                    border: const OutlineInputBorder(),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return l10n.serverNameRequired;
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _urlController,
                  decoration: InputDecoration(
                    labelText: l10n.serverUrl,
                    hintText: l10n.serverUrlHint,
                    prefixIcon: const Icon(Icons.link),
                    border: const OutlineInputBorder(),
                  ),
                  keyboardType: TextInputType.url,
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return l10n.serverUrlRequired;
                    }
                    final uri = Uri.tryParse(value.trim());
                    if (uri == null || !uri.hasScheme) {
                      return l10n.serverUrlInvalid;
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _usernameController,
                  decoration: InputDecoration(
                    labelText: l10n.username,
                    prefixIcon: const Icon(Icons.person),
                    border: const OutlineInputBorder(),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return l10n.usernameRequired;
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _passwordController,
                  decoration: InputDecoration(
                    labelText: l10n.password,
                    prefixIcon: const Icon(Icons.lock),
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility
                            : Icons.visibility_off,
                      ),
                      onPressed: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                    ),
                  ),
                  obscureText: _obscurePassword,
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return l10n.passwordRequired;
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                // Test Connection Button
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _isTesting || _isSaving ? null : _testConnection,
                    icon: _isTesting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.wifi_find),
                    label: Text(l10n.testConnection),
                  ),
                ),
                if (_testResult != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: _testResult!.startsWith('Success')
                          ? Colors.green.withAlpha(20)
                          : Colors.red.withAlpha(20),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _testResult!.startsWith('Success')
                              ? Icons.check_circle
                              : Icons.error,
                          size: 16,
                          color: _testResult!.startsWith('Success')
                              ? Colors.green
                              : Colors.red,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _testResult!,
                            style: TextStyle(
                              fontSize: 12,
                              color: _testResult!.startsWith('Success')
                                  ? Colors.green
                                  : Colors.red,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: _isSaving || _isTesting ? null : _saveServer,
          child: _isSaving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(isEditing ? l10n.save : l10n.add),
        ),
      ],
    );
  }

  Future<void> _testConnection() async {
    if (!_formKey.currentState!.validate()) return;

    final l10n = widget.l10n;
    setState(() {
      _isTesting = true;
      _testResult = null;
    });

    try {
      // Create a temporary service for testing
      final testService = WebDavService();
      final testServer = ServerConfig.create(
        name: _nameController.text.trim(),
        serverUrl: _urlController.text.trim(),
        username: _usernameController.text.trim(),
        password: _passwordController.text,
      );

      testService.initializeWithServer(testServer);
      final result = await testService.testConnection();

      if (result.isSuccess) {
        setState(() => _testResult = l10n.testConnectionSuccess);
      } else {
        setState(
          () => _testResult = l10n.testConnectionFailed(
            result.error?.userMessage ?? 'Unknown error',
          ),
        );
      }
    } catch (e) {
      setState(() => _testResult = l10n.testConnectionFailed(e.toString()));
    } finally {
      setState(() => _isTesting = false);
    }
  }

  /// Keep only the first visible character (handles multi-codepoint emoji).
  String _trimEmoji(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return '';
    return trimmed.characters.first;
  }

  Future<void> _saveServer() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);

    try {
      final ServerConfig newServer;
      if (widget.server != null) {
        newServer = widget.server!.copyWith(
          name: _nameController.text.trim(),
          serverUrl: _urlController.text.trim(),
          username: _usernameController.text.trim(),
          password: _passwordController.text,
          emoji: _trimEmoji(_emojiController.text),
        );
      } else {
        newServer = ServerConfig.create(
          name: _nameController.text.trim(),
          serverUrl: _urlController.text.trim(),
          username: _usernameController.text.trim(),
          password: _passwordController.text,
          emoji: _trimEmoji(_emojiController.text),
        );
      }

      await widget.onSave(newServer);
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }
}

class _SettingsEntry extends StatelessWidget {
  final String label;
  final Widget child;

  const _SettingsEntry({required this.label, required this.child});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 15),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          const SizedBox(width: 10),
          SizedBox(width: 150, child: child),
        ],
      ),
    );
  }
}

class _BooleanEntry extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _BooleanEntry({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _SettingsEntry(
      label: label,
      child: Stack(
        children: [
          Container(
            width: double.infinity,
            height: 50,
            decoration: BoxDecoration(
              color: theme.inputDecorationTheme.fillColor,
              borderRadius: BorderRadius.circular(5),
            ),
          ),
          Positioned.fill(
            child: Center(
              child: Switch(
                value: value,
                onChanged: onChanged,
                thumbColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.selected)) {
                    return theme.colorScheme.onPrimary;
                  }
                  return theme.colorScheme.outline;
                }),
                trackColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.selected)) {
                    return theme.colorScheme.primary;
                  }
                  return theme.colorScheme.surface;
                }),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ButtonEntry extends StatelessWidget {
  final String label;
  final String buttonLabel;
  final bool enabled;
  final VoidCallback onTap;

  const _ButtonEntry({
    super.key,
    required this.label,
    required this.buttonLabel,
    this.enabled = true,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return _SettingsEntry(
      label: label,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 50),
        child: TextButton(
          style: TextButton.styleFrom(
            backgroundColor: Theme.of(context).inputDecorationTheme.fillColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(5),
            ),
            foregroundColor: Theme.of(context).colorScheme.onSurface,
            padding: EdgeInsets.zero,
          ),
          onPressed: enabled ? onTap : null,
          child: Center(
            child: Text(
              buttonLabel,
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}

/// A settings section with title, icon, and children.
class _SettingsSection extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<Widget> children;

  const _SettingsSection({
    required this.title,
    required this.icon,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 15),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.only(left: 15, right: 15, top: 15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 10),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}
