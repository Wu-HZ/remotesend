import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../models/app_config.dart';
import '../models/gotify_models.dart';
import '../models/server_config.dart';
import '../models/server_endpoint.dart';
import '../services/config_service.dart';

/// Provider for the ConfigService singleton.
final configServiceProvider = Provider<ConfigService>((ref) {
  return ConfigService();
});

/// State notifier for managing app configuration.
class ConfigNotifier extends StateNotifier<AsyncValue<AppConfig>> {
  final ConfigService _configService;
  Future<void> _saveTail = Future.value();
  AppConfig? _committed;
  int _revision = 0;

  AppConfig _normalize(AppConfig config) {
    final ids = <String>{gotifyTextServerId};
    final servers = config.servers.map((server) {
      if (server.id.isNotEmpty && ids.add(server.id)) return server;
      final id = const Uuid().v4();
      ids.add(id);
      return server.copyWith(id: id);
    }).toList();
    return config.copyWith(servers: servers).normalizeServerSelections();
  }

  ConfigNotifier(this._configService) : super(const AsyncValue.loading());

  /// Initialize and load configuration.
  Future<void> initialize() async {
    state = const AsyncValue.loading();
    try {
      await _configService.initialize();
      final config = await _configService.loadConfig();
      if (!mounted) return;
      _committed = _normalize(config);
      state = AsyncValue.data(_committed!);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  /// Update and persist configuration.
  Future<bool> updateConfig(AppConfig newConfig) =>
      _persist(newConfig, _configService.saveConfig);

  Future<bool> _persist(
    AppConfig config,
    Future<bool> Function(AppConfig) save,
  ) {
    _committed ??= state.valueOrNull;
    final candidate = _normalize(config), revision = ++_revision;
    state = AsyncValue.data(candidate);
    final result = Completer<bool>();
    _saveTail = _saveTail.then((_) async {
      var success = false;
      try {
        success = await save(candidate);
      } catch (_) {
        /* Keep usable configuration on storage errors. */
      }
      if (success) _committed = candidate;
      if (mounted && revision == _revision && !success && _committed != null) {
        state = AsyncValue.data(_committed!);
      }
      result.complete(success);
    });
    return result.future;
  }

  /// Add a new server to the configuration.
  Future<bool> addServer(ServerConfig server) async {
    final currentConfig = state.valueOrNull;
    if (currentConfig == null) return false;

    final updatedServers = [...currentConfig.servers, server];
    final newConfig = currentConfig.copyWith(
      servers: updatedServers,
      // If this is the first server, make it active for both text and files
      activeTextServerId: currentConfig.activeTextServerId ?? server.id,
      activeFilesServerId: currentConfig.activeFilesServerId ?? server.id,
    );

    return updateConfig(newConfig);
  }

  /// Update an existing server configuration.
  Future<bool> updateServer(ServerConfig server) async {
    final currentConfig = state.valueOrNull;
    if (currentConfig == null) return false;

    final updatedServers = currentConfig.servers.map((s) {
      return s.id == server.id ? server : s;
    }).toList();

    final newConfig = currentConfig.copyWith(servers: updatedServers);
    return updateConfig(newConfig);
  }

  /// Delete a server from the configuration.
  Future<bool> deleteServer(String serverId) async {
    final currentConfig = state.valueOrNull;
    if (currentConfig == null) return false;

    final updatedServers = currentConfig.servers
        .where((s) => s.id != serverId)
        .toList();

    // If deleting the active text server, select another one
    String? newTextServerId = currentConfig.activeTextServerId;
    if (currentConfig.activeTextServerId == serverId) {
      newTextServerId = updatedServers.isNotEmpty
          ? updatedServers.first.id
          : null;
    }

    // If deleting the active files server, select another one
    String? newFilesServerId = currentConfig.activeFilesServerId;
    if (currentConfig.activeFilesServerId == serverId) {
      newFilesServerId = updatedServers.isNotEmpty
          ? updatedServers.first.id
          : null;
    }

    final newConfig = currentConfig
        .copyWithNullActiveServers(
          servers: updatedServers,
          clearText: newTextServerId == null,
          clearFiles: newFilesServerId == null,
        )
        .copyWith(
          activeTextServerId: newTextServerId,
          activeFilesServerId: newFilesServerId,
        );

    return updateConfig(newConfig);
  }

  /// Switch the active server for Text Bridge.
  Future<bool> switchTextServer(String serverId) async {
    final currentConfig = state.valueOrNull;
    if (currentConfig == null) return false;
    if (serverId == gotifyTextServerId) {
      if (!currentConfig.gotify.registerAsTextServer) return false;
      return updateConfig(currentConfig.copyWith(activeTextServerId: serverId));
    }

    // Verify the server exists
    final serverExists = currentConfig.servers.any(
      (s) => s.id == serverId && s.enabled,
    );
    if (!serverExists) return false;

    // Update lastUsed timestamp for the server
    final updatedServers = currentConfig.servers.map((s) {
      if (s.id == serverId) {
        return s.copyWith(lastUsed: DateTime.now());
      }
      return s;
    }).toList();

    final newConfig = currentConfig.copyWith(
      servers: updatedServers,
      activeTextServerId: serverId,
    );

    return updateConfig(newConfig);
  }

  /// Switch the active server for File Depot.
  Future<bool> switchFilesServer(String serverId) async {
    if (serverId == gotifyTextServerId) return false;
    final currentConfig = state.valueOrNull;
    if (currentConfig == null) return false;

    // Verify the server exists
    final serverExists = currentConfig.servers.any((s) => s.id == serverId);
    if (!serverExists) return false;

    // Update lastUsed timestamp for the server
    final updatedServers = currentConfig.servers.map((s) {
      if (s.id == serverId) {
        return s.copyWith(lastUsed: DateTime.now());
      }
      return s;
    }).toList();

    final newConfig = currentConfig.copyWith(
      servers: updatedServers,
      activeFilesServerId: serverId,
    );

    return updateConfig(newConfig);
  }

  /// Set server for a specific feature (text or files).
  Future<bool> setServerForFeature(
    String serverId, {
    required bool forText,
    required bool forFiles,
  }) async {
    if (serverId == gotifyTextServerId) {
      if (forFiles || !forText) return false;
      return switchTextServer(serverId);
    }
    final currentConfig = state.valueOrNull;
    if (currentConfig == null) return false;

    // Verify the server exists
    final serverExists = currentConfig.servers.any((s) => s.id == serverId);
    if (!serverExists) return false;

    final newConfig = currentConfig.copyWith(
      activeTextServerId: forText ? serverId : currentConfig.activeTextServerId,
      activeFilesServerId: forFiles
          ? serverId
          : currentConfig.activeFilesServerId,
    );

    return updateConfig(newConfig);
  }

  /// Enable portable mode (save config to JSON file).
  Future<bool> enablePortableMode() async {
    final currentConfig = state.valueOrNull;
    if (currentConfig == null) return false;

    return _persist(
      currentConfig.copyWith(portableMode: true),
      _configService.enablePortableMode,
    );
  }

  /// Disable portable mode (switch to SharedPreferences).
  Future<bool> disablePortableMode() async {
    final currentConfig = state.valueOrNull;
    if (currentConfig == null) return false;

    return _persist(
      currentConfig.copyWith(portableMode: false),
      _configService.disablePortableMode,
    );
  }

  /// Clear all configuration.
  Future<void> clearConfig() async {
    await _persist(AppConfig(), (_) async {
      await _configService.clearConfig();
      return true;
    });
  }

  /// Export current config as JSON string.
  String? exportToString() {
    final config = state.valueOrNull;
    if (config == null) return null;
    return config.toJsonString();
  }

  /// Import servers from a JSON config string.
  /// Returns number of newly added servers (skip duplicates by URL).
  Future<int> importFromString(String jsonString) async {
    final currentConfig = state.valueOrNull;
    if (currentConfig == null) return 0;

    AppConfig imported;
    try {
      imported = AppConfig.fromJsonString(jsonString);
    } catch (_) {
      return -1; // parse error
    }

    String key(ServerConfig server) {
      final uri = Uri.tryParse(server.serverUrl.trim());
      if (uri == null || uri.host.isEmpty) {
        return '${server.serverUrl}::${server.username}';
      }
      return '${uri.replace(host: uri.host.toLowerCase(), path: uri.path.replaceFirst(RegExp(r'/+$'), ''), fragment: '').normalizePath()}::${server.username}';
    }

    final existingUrls = currentConfig.servers.map(key).toSet();
    final ids = currentConfig.servers.map((s) => s.id).toSet()
      ..add(gotifyTextServerId);
    final newServers = <ServerConfig>[];
    for (var server in imported.servers) {
      final uri = Uri.tryParse(server.serverUrl.trim());
      if (!server.isConfigured ||
          uri == null ||
          !['http', 'https'].contains(uri.scheme) ||
          uri.host.isEmpty ||
          !existingUrls.add(key(server))) {
        continue;
      }
      if (server.id.isEmpty || !ids.add(server.id)) {
        final id = const Uuid().v4();
        ids.add(id);
        server = server.copyWith(id: id);
      }
      newServers.add(server);
    }

    if (newServers.isEmpty) return 0;

    final updated = currentConfig.copyWith(
      servers: [...currentConfig.servers, ...newServers],
      // If no active server yet, set the first imported one
      activeTextServerId:
          currentConfig.activeTextServerId ?? newServers.first.id,
      activeFilesServerId:
          currentConfig.activeFilesServerId ?? newServers.first.id,
    );

    return await updateConfig(updated)
        ? newServers.length
        : -2; // storage failure, not invalid JSON
  }

  /// Toggle whether a server is enabled.
  Future<bool> toggleServerEnabled(String serverId) async {
    final currentConfig = state.valueOrNull;
    if (currentConfig == null) return false;

    final serverIndex = currentConfig.servers.indexWhere(
      (s) => s.id == serverId,
    );
    if (serverIndex == -1) return false;

    final server = currentConfig.servers[serverIndex];
    final disabling = server.enabled;

    final updatedServers = currentConfig.servers.map((s) {
      if (s.id == serverId) {
        return s.copyWith(enabled: !s.enabled);
      }
      return s;
    }).toList();

    var newConfig = currentConfig.copyWith(servers: updatedServers);

    // If disabling the active text server, switch to another enabled server
    if (disabling && currentConfig.activeTextServerId == serverId) {
      final fallback = updatedServers.where((s) => s.enabled).firstOrNull;
      newConfig = newConfig.copyWith(activeTextServerId: fallback?.id);
    }

    // If disabling the active files server, switch to another enabled server
    if (disabling && currentConfig.activeFilesServerId == serverId) {
      final fallback = updatedServers.where((s) => s.enabled).firstOrNull;
      newConfig = newConfig.copyWith(activeFilesServerId: fallback?.id);
    }

    return updateConfig(newConfig);
  }
}

/// Provider for the configuration state.
final configProvider =
    StateNotifierProvider<ConfigNotifier, AsyncValue<AppConfig>>((ref) {
      final configService = ref.watch(configServiceProvider);
      return ConfigNotifier(configService);
    });

/// Convenience provider to check if config is ready and valid.
final isConfiguredProvider = Provider<bool>((ref) {
  final configAsync = ref.watch(configProvider);
  return configAsync.maybeWhen(
    data: (config) => config.isConfigured,
    orElse: () => false,
  );
});

/// Whether successful transfer records are automatically removed after 5 minutes.
final autoClearTransferHistoryProvider = Provider<bool>((ref) {
  return ref.watch(configProvider).valueOrNull?.autoClearTransferHistory ??
      true;
});

/// Provider for portable mode status.
final isPortableModeProvider = Provider<bool>((ref) {
  final configAsync = ref.watch(configProvider);
  return configAsync.maybeWhen(
    data: (config) => config.portableMode,
    orElse: () => false,
  );
});

/// Provider to check if portable mode is available on current platform.
final portableModeAvailableProvider = Provider<bool>((ref) {
  final configService = ref.watch(configServiceProvider);
  return configService.portableConfigPath.isNotEmpty;
});

/// Gotify settings for this device.
final gotifyConfigProvider = Provider<GotifyConfig>((ref) {
  final configAsync = ref.watch(configProvider);
  return configAsync.maybeWhen(
    data: (config) => config.gotify,
    orElse: GotifyConfig.new,
  );
});

/// Provider for the list of all configured servers (including disabled).
final serversListProvider = Provider<List<ServerConfig>>((ref) {
  final configAsync = ref.watch(configProvider);
  return configAsync.maybeWhen(
    data: (config) => config.servers,
    orElse: () => [],
  );
});

/// Provider for the list of enabled servers only (used in selector dropdowns).
final enabledServersProvider = Provider<List<ServerConfig>>((ref) {
  final allServers = ref.watch(serversListProvider);
  return allServers
      .where((s) => s.enabled && s.id != gotifyTextServerId)
      .toList();
});

/// Provider for the active server for Text Bridge.
final activeTextServerProvider = Provider<ServerConfig?>((ref) {
  final configAsync = ref.watch(configProvider);
  return configAsync.maybeWhen(
    data: (config) {
      final server = config.activeTextServer;
      if (server != null && !server.enabled) return null;
      return server;
    },
    orElse: () => null,
  );
});

/// Provider for the active server for File Depot.
final activeFilesServerProvider = Provider<ServerConfig?>((ref) {
  final configAsync = ref.watch(configProvider);
  return configAsync.maybeWhen(
    data: (config) {
      final server = config.activeFilesServer;
      if (server != null && !server.enabled) return null;
      return server;
    },
    orElse: () => null,
  );
});

/// Provider for the currently active server (backward-compatible, defaults to text).
final activeServerProvider = Provider<ServerConfig?>((ref) {
  return ref.watch(activeTextServerProvider);
});

/// Provider to check if text is configured.
final isTextConfiguredProvider = Provider<bool>((ref) {
  final configAsync = ref.watch(configProvider);
  return configAsync.maybeWhen(
    data: (config) => config.isTextConfigured,
    orElse: () => false,
  );
});

/// Provider to check if files is configured.
final isFilesConfiguredProvider = Provider<bool>((ref) {
  final configAsync = ref.watch(configProvider);
  return configAsync.maybeWhen(
    data: (config) => config.isFilesConfigured,
    orElse: () => false,
  );
});

/// Provider for the current theme mode ('system', 'light', 'dark').
final themeModeProvider = Provider<String>((ref) {
  final configAsync = ref.watch(configProvider);
  return configAsync.maybeWhen(
    data: (config) => config.themeMode,
    orElse: () => 'system',
  );
});

/// Provider for the primary color as int.
final primaryColorProvider = Provider<int>((ref) {
  final configAsync = ref.watch(configProvider);
  return configAsync.maybeWhen(
    data: (config) => config.primaryColor,
    orElse: () => 0xFF009688, // Default teal
  );
});

/// Provider for whether to use dynamic color.
final useDynamicColorProvider = Provider<bool>((ref) {
  final configAsync = ref.watch(configProvider);
  return configAsync.maybeWhen(
    data: (config) => config.useDynamicColor,
    orElse: () => true,
  );
});

/// Provider for the current locale ('system', 'en', 'zh').
final localeProvider = Provider<String>((ref) {
  final configAsync = ref.watch(configProvider);
  return configAsync.maybeWhen(
    data: (config) => config.locale,
    orElse: () => 'system',
  );
});
