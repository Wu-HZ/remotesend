import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../l10n/app_localizations.dart';
import '../models/server_endpoint.dart';
import '../models/text_message.dart';
import '../services/clipboard_auto_send_session.dart';
import '../services/text_clipboard_service.dart';
import '../providers/config_provider.dart';
import '../providers/clipboard_sync_provider.dart';
import '../providers/gotify_provider.dart';
import '../providers/webdav_provider.dart';
import '../providers/message_history_provider.dart';
import '../widgets/text_endpoint_selector.dart';
import '../providers/text_endpoint_provider.dart';
import '../providers/text_send_provider.dart';
import '../models/gotify_text_message.dart';
import '../providers/gotify_text_session_provider.dart';
import '../widgets/storage_usage_widget.dart';

String _realtimeFailureLabel(
  RealtimeTextFailure failure,
  AppLocalizations l10n,
) => switch (failure) {
  RealtimeTextFailure.notReady => l10n.gotifyTextNotReady,
  RealtimeTextFailure.empty => l10n.gotifyTextEmpty,
  RealtimeTextFailure.tooLarge => l10n.gotifyTextTooLarge,
  RealtimeTextFailure.queueFull => l10n.gotifyTextQueueFull,
  RealtimeTextFailure.sendFailed => l10n.gotifyTextSendFailed,
  RealtimeTextFailure.uncertain => l10n.gotifyTextUncertain,
};

/// Shared text presentation; transport capabilities only hide unsupported controls.
class TextBridgeScreen extends ConsumerWidget {
  const TextBridgeScreen({super.key, this.isActive = true});
  final bool isActive;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final endpoint = ref.watch(activeTextEndpointProvider);
    if (endpoint == null && ref.watch(textServerEndpointsProvider).isNotEmpty) {
      return const ChooseTextEndpointScreen();
    }
    final realtime = endpoint is GotifyTextEndpoint;
    return _TextBridgePage(
      key: ValueKey(realtime),
      isActive: isActive,
      realtime: realtime,
    );
  }
}

class _TextBridgePage extends ConsumerStatefulWidget {
  const _TextBridgePage({
    super.key,
    required this.isActive,
    required this.realtime,
  });
  final bool isActive;
  final bool realtime;
  @override
  ConsumerState<_TextBridgePage> createState() => _TextBridgeScreenState();
}

class _TextBridgeScreenState extends ConsumerState<_TextBridgePage> {
  final _textController = TextEditingController();
  final _scrollController = ScrollController();
  final _focusNode = FocusNode();
  final _expandedFocusNode = FocusNode();
  late final ClipboardAutoSendSession _clipboardAutoSend;
  bool _initialized = false;
  bool _isExpandedEditorOpen = false;
  final Set<String> _expandedMessages = {};
  final Set<String> _deletingMessages = {};

  static final _urlRegex = RegExp(
    r'https?://[^\s<>"{}|\\^`\[\]]+',
    caseSensitive: false,
  );

  @override
  void initState() {
    super.initState();
    _textController.addListener(_onTextChanged);
    final clipboard = ref.read(textClipboardServiceProvider);
    _clipboardAutoSend = ClipboardAutoSendSession(
      readText: clipboard.readText,
      sendText: (text) => ref.read(textSendControllerProvider).send(text),
      canSend: () =>
          !ref.read(textSendingProvider) &&
          !ref.read(clipboardSyncEnabledProvider),
      canRead: () {
        // Desktop must keep polling while the user copies in another window.
        final mobile =
            defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS;
        return !mobile ||
            WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
      },
      isInternalText: clipboard.isInternalText,
      onError: (error) {
        if (!mounted) return;
        final l10n = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error == ClipboardAutoSendError.read
                  ? l10n.clipboardAutoSendReadFailed
                  : l10n.clipboardAutoSendFailed,
            ),
          ),
        );
      },
    )..addListener(_onTextChanged);
    if (!widget.realtime) Future.microtask(_initialize);
  }

  @override
  void didUpdateWidget(covariant _TextBridgePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.isActive) _clipboardAutoSend.stop();
  }

  Future<void> _initialize() async {
    if (!mounted || widget.realtime || _initialized) return;
    _initialized = true;

    final status = ref.read(textConnectionStatusProvider);
    if (status.state != WebDavConnectionState.connected) {
      _initialized = false;
      return;
    }

    await ref.read(messageHistoryProvider.notifier).initialize();
    _scrollToBottom();
  }

  void _onTextChanged() {
    setState(() {});
  }

  @override
  void dispose() {
    _clipboardAutoSend.removeListener(_onTextChanged);
    _clipboardAutoSend.dispose();
    _textController.removeListener(_onTextChanged);
    _textController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    _expandedFocusNode.dispose();
    super.dispose();
  }

  void _scrollToBottomIfNearEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      final pos = _scrollController.position;
      if (pos.pixels >= pos.maxScrollExtent - 100) {
        _scrollController.animateTo(
          pos.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  List<String> _extractUrls(String text) {
    return _urlRegex.allMatches(text.trim()).map((m) => m.group(0)!).toList();
  }

  @override
  Widget build(BuildContext context) {
    final gotify = widget.realtime ? ref.watch(gotifyConfigProvider) : null;
    final gotifyConnection = widget.realtime ? ref.watch(gotifyProvider) : null;
    final realtime = widget.realtime
        ? ref.watch(gotifyTextSessionProvider)
        : null;
    final isConfigured = widget.realtime
        ? gotify!.hasCredentials && gotify.registerAsTextServer
        : ref.watch(isTextConfiguredProvider);
    final connectionStatus = widget.realtime
        ? const ConnectionStatus.disconnected()
        : ref.watch(textConnectionStatusProvider);
    final historyState = widget.realtime
        ? const MessageHistoryState()
        : ref.watch(messageHistoryProvider);
    final localName = ref.watch(localNameProvider);
    final selectedDate = widget.realtime ? '' : ref.watch(selectedDateProvider);
    final activeServer = widget.realtime
        ? null
        : ref.watch(activeTextServerProvider);
    final realtimeMessages = {
      for (final message in realtime?.messages ?? <GotifyTextMessage>[])
        message.id: message,
    };
    final messages = realtime == null
        ? historyState.messages
        : realtime.messages
              .map(
                (message) => TextMessage(
                  id: message.id,
                  content: message.content,
                  senderName: message.event.senderName,
                  isLocal: message.isLocal,
                  timestamp: message.event.createdAt,
                ),
              )
              .toList();
    final isSending = realtime?.isSending ?? historyState.isSending;
    String? error = realtime?.failure == null
        ? historyState.error
        : _realtimeFailureLabel(
            realtime!.failure!,
            AppLocalizations.of(context)!,
          );
    if ((realtime?.droppedCount ?? 0) > 0) {
      error = [
        if (error != null) error,
        AppLocalizations.of(
          context,
        )!.gotifyDroppedTexts(realtime!.droppedCount),
      ].join('\n');
    }
    final servers = ref.watch(textServerEndpointsProvider);
    final ownOnLeft =
        ref.watch(configProvider).valueOrNull?.chatOwnMessageLeft ?? false;
    final l10n = AppLocalizations.of(context)!;
    final globalSync = ref.watch(clipboardSyncEnabledProvider);
    ref.listen(clipboardSyncEnabledProvider, (_, enabled) {
      if (enabled) _clipboardAutoSend.stop();
    });

    if (widget.realtime) {
      ref.listen(gotifyProvider, (_, next) {
        if (!next.isConnected || next.applicationId == null) {
          _clipboardAutoSend.stop();
        }
      });
      ref.listen(gotifyConfigProvider, (previous, next) {
        if (!next.registerAsTextServer ||
            !next.enabled ||
            (previous != null &&
                gotifyTextIdentity(previous) != gotifyTextIdentity(next))) {
          _clipboardAutoSend.stop();
        }
      });
      ref.listen(gotifyTextSessionProvider, (previous, next) {
        if (previous?.messages.lastOrNull?.id != next.messages.lastOrNull?.id) {
          _scrollToBottomIfNearEnd();
        }
      });
    } else {
      ref.listen(textConnectionStatusProvider, (previous, next) {
        if (next.state != WebDavConnectionState.connected) {
          _clipboardAutoSend.stop();
        }
      });
      ref.listen(activeTextServerProvider, (previous, next) {
        if (previous != next) _clipboardAutoSend.stop();
      });
      ref.listen<MessageHistoryState>(messageHistoryProvider, (previous, next) {
        if ((previous?.messages.length ?? 0) < next.messages.length) {
          _scrollToBottomIfNearEnd();
        }
      });
    }

    if (!widget.realtime &&
        !_initialized &&
        connectionStatus.state == WebDavConnectionState.connected) {
      Future.microtask(_initialize);
    }

    final isConnected = widget.realtime
        ? gotify!.isConfigured &&
              gotifyConnection!.isConnected &&
              gotifyConnection.applicationId != null
        : connectionStatus.state == WebDavConnectionState.connected;
    final canSync = isConfigured && isConnected;

    return LayoutBuilder(
      builder: (context, constraints) {
        final showServerList =
            servers.length > 1 && constraints.maxWidth >= 650;

        return Scaffold(
          appBar: AppBar(
            backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
            surfaceTintColor: Colors.transparent,
            title: Row(
              children: [
                if (!widget.realtime && canSync)
                  StorageUsageWidget(
                    provider: textStorageUsageProvider,
                    clearDescription: l10n.clearAllTexts(
                      activeServer?.name ?? '',
                    ),
                    onClear: () async {
                      final service = ref.read(webDavTextServiceProvider);
                      final result = await service.clearAllMessages();
                      if (result.isSuccess) {
                        if (activeServer != null) {
                          final now = DateTime.now();
                          final date =
                              '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
                          await ref
                              .read(gotifyProvider.notifier)
                              .publishTextChanged(
                                server: activeServer,
                                date: date,
                              );
                        }
                        ref.read(messageHistoryProvider.notifier).refresh();
                      }
                      return result.isSuccess;
                    },
                  ),
                if (widget.realtime)
                  IconButton(
                    key: const ValueKey('gotify-clear-session'),
                    tooltip: l10n.gotifyClearSession,
                    onPressed: isSending || (messages.isEmpty && error == null)
                        ? null
                        : ref.read(gotifyTextSessionProvider.notifier).clear,
                    icon: const Icon(Icons.delete_outline),
                  ),
                const Spacer(),
                if (!widget.realtime)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        key: const ValueKey('text-date-previous'),
                        onPressed: canSync && !historyState.isLoading
                            ? () => _changeSelectedDate(selectedDate, -1)
                            : null,
                        icon: const Icon(Icons.chevron_left),
                        tooltip: l10n.previousDay,
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints.tightFor(
                          width: 36,
                          height: 36,
                        ),
                        padding: EdgeInsets.zero,
                      ),
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          key: const ValueKey('text-date-picker'),
                          onTap: canSync
                              ? () => _showDatePicker(
                                  historyState.availableDates,
                                  l10n,
                                )
                              : null,
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            child: Transform.translate(
                              offset: const Offset(0, 8),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Transform.translate(
                                      offset: const Offset(0, 2),
                                      child: Text(
                                        _formatDateForTitle(selectedDate, l10n),
                                        maxLines: 1,
                                      ),
                                    ),
                                  ),
                                  if (canSync) ...[
                                    const SizedBox(height: 2),
                                    Transform.translate(
                                      offset: const Offset(0, -2),
                                      child: const Icon(
                                        Icons.arrow_drop_down,
                                        size: 18,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('text-date-next'),
                        onPressed:
                            canSync &&
                                !historyState.isLoading &&
                                !_isToday(selectedDate)
                            ? () => _changeSelectedDate(selectedDate, 1)
                            : null,
                        icon: const Icon(Icons.chevron_right),
                        tooltip: l10n.nextDay,
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints.tightFor(
                          width: 36,
                          height: 36,
                        ),
                        padding: EdgeInsets.zero,
                      ),
                    ],
                  ),
                const Spacer(),
              ],
            ),
            actions: [
              if (servers.isNotEmpty) const TextEndpointSelector(),
              if (widget.realtime || canSync)
                IconButton(
                  key: const ValueKey('text-refresh'),
                  onPressed: historyState.isLoading ? null : _manualRefresh,
                  icon: historyState.isLoading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh),
                  tooltip: l10n.refresh,
                ),
            ],
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: showServerList ? 846 : 630),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (showServerList) const TextEndpointPanel(),
                  Expanded(
                    child: Column(
                      children: [
                        if (!canSync)
                          _buildWarningBanner(
                            isConfigured,
                            connectionStatus.state,
                            l10n,
                          ),
                        Expanded(
                          child: historyState.isLoading && messages.isEmpty
                              ? const Center(child: CircularProgressIndicator())
                              : messages.isEmpty
                              ? _buildEmptyState(selectedDate, l10n)
                              : _buildMessageList(
                                  messages,
                                  localName,
                                  l10n,
                                  ownOnLeft,
                                  realtimeMessages: realtimeMessages,
                                  canRetry: canSync && !isSending,
                                ),
                        ),
                        if (error != null)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            color: Colors.red.withAlpha(20),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.error_outline,
                                  color: Colors.red,
                                  size: 16,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    error,
                                    style: const TextStyle(
                                      color: Colors.red,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.close, size: 16),
                                  onPressed: () {
                                    if (widget.realtime) {
                                      ref
                                          .read(
                                            gotifyTextSessionProvider.notifier,
                                          )
                                          .clearError();
                                    } else {
                                      ref
                                          .read(messageHistoryProvider.notifier)
                                          .clearError();
                                    }
                                  },
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                ),
                              ],
                            ),
                          ),
                        if (widget.realtime || _isToday(selectedDate))
                          _buildInputArea(canSync, isSending, l10n, globalSync),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  String _formatDateForTitle(String date, AppLocalizations l10n) {
    final now = DateTime.now();
    final todayStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final yesterday = now.subtract(const Duration(days: 1));
    final yesterdayStr =
        '${yesterday.year}-${yesterday.month.toString().padLeft(2, '0')}-${yesterday.day.toString().padLeft(2, '0')}';

    if (date == todayStr) {
      return l10n.today;
    } else if (date == yesterdayStr) {
      return l10n.yesterday;
    } else {
      return date;
    }
  }

  bool _isToday(String date) {
    final now = DateTime.now();
    final todayStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    return date == todayStr;
  }

  void _showDatePicker(List<String> availableDates, AppLocalizations l10n) {
    showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                l10n.selectDate,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: availableDates.length,
                itemBuilder: (context, index) {
                  final date = availableDates[index];
                  final selectedDate = ref.read(selectedDateProvider);
                  final isSelected = date == selectedDate;

                  return ListTile(
                    title: Text(_formatDateForTitle(date, l10n)),
                    subtitle: Text(date),
                    trailing: isSelected ? const Icon(Icons.check) : null,
                    selected: isSelected,
                    onTap: () {
                      Navigator.pop(context);
                      _selectDate(date);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _selectDate(String date) {
    ref.read(selectedDateProvider.notifier).state = date;
    ref.read(messageHistoryProvider.notifier).loadMessagesForDate(date);
  }

  void _changeSelectedDate(String date, int days) {
    final current = DateTime.parse(date);
    final next = current.add(Duration(days: days));
    final formatted =
        '${next.year}-${next.month.toString().padLeft(2, '0')}-${next.day.toString().padLeft(2, '0')}';
    _selectDate(formatted);
  }

  Future<void> _manualRefresh() async {
    // Keep the same toolbar for both transports; Gotify has no history to fetch.
    if (widget.realtime) return;
    await ref.read(messageHistoryProvider.notifier).refresh();
  }

  Widget _buildWarningBanner(
    bool isConfigured,
    WebDavConnectionState connectionState,
    AppLocalizations l10n,
  ) {
    String message;
    IconData icon;

    if (widget.realtime) {
      final config = ref.read(gotifyConfigProvider);
      final status = ref.read(gotifyProvider);
      final connecting =
          config.isConfigured &&
          (status.status == GotifyConnectionStatus.connecting ||
              status.status == GotifyConnectionStatus.reconnecting ||
              (status.isConnected && status.applicationId == null));
      message = connecting
          ? l10n.connectionStatusConnecting
          : l10n.gotifyTextNotReady;
      icon = connecting ? Icons.sync : Icons.cloud_off;
    } else if (!isConfigured) {
      message = l10n.configureWebDavToSync;
      icon = Icons.settings;
    } else if (connectionState == WebDavConnectionState.connecting) {
      message = l10n.connectionStatusConnecting;
      icon = Icons.sync;
    } else if (connectionState != WebDavConnectionState.connected) {
      message = l10n.notConnectedTestInSettings;
      icon = Icons.cloud_off;
    } else {
      return const SizedBox.shrink();
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: Colors.orange.withAlpha(30),
      child: Row(
        children: [
          Icon(icon, color: Colors.orange, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: const TextStyle(color: Colors.orange)),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(String selectedDate, AppLocalizations l10n) {
    final isToday = widget.realtime || _isToday(selectedDate);

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.chat_bubble_outline,
            size: 64,
            color: Theme.of(context).colorScheme.outline,
          ),
          const SizedBox(height: 16),
          Text(
            isToday ? l10n.noMessagesYet : l10n.noMessagesOnThisDay,
            style: TextStyle(
              fontSize: 16,
              color: Theme.of(context).colorScheme.outline,
            ),
          ),
          if (isToday) ...[
            const SizedBox(height: 8),
            Text(
              l10n.sendMessageToGetStarted,
              style: TextStyle(
                fontSize: 14,
                color: Theme.of(context).colorScheme.outline.withAlpha(150),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMessageList(
    List<TextMessage> messages,
    String localName,
    AppLocalizations l10n,
    bool ownOnLeft, {
    Map<String, GotifyTextMessage> realtimeMessages = const {},
    bool canRetry = false,
  }) {
    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: messages.length,
      itemBuilder: (context, index) {
        final message = messages[index];
        return _buildMessageBubble(
          message,
          localName,
          l10n,
          ownOnLeft,
          key: ValueKey(message.id),
          realtime: realtimeMessages[message.id],
          canRetry: canRetry,
        );
      },
    );
  }

  Widget _buildMessageBubble(
    TextMessage message,
    String localName,
    AppLocalizations l10n,
    bool ownOnLeft, {
    Key? key,
    GotifyTextMessage? realtime,
    bool canRetry = false,
  }) {
    final isLocal = message.isLocal;
    final showRight = isLocal && !ownOnLeft; // own messages on right side
    final showLeft =
        !isLocal || (isLocal && ownOnLeft); // all left-side messages
    final colorScheme = Theme.of(context).colorScheme;
    final urls = _extractUrls(message.content);
    final isDeleting = _deletingMessages.contains(message.id);
    final isExpanded = _expandedMessages.contains(message.id);
    final needsExpand =
        message.content.split('\n').length > 6 || message.content.length > 300;

    final displayContent = (needsExpand && !isExpanded)
        ? _truncateContent(message.content)
        : message.content;

    final textColor = isLocal ? Colors.white : colorScheme.onSurface;
    final messageStyle = TextStyle(
      fontSize: 14,
      color: textColor,
      fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
    );
    final timeColor = isLocal
        ? Colors.white.withAlpha(150)
        : colorScheme.outline;
    final linkColor = isLocal
        ? Colors.white.withAlpha(230)
        : colorScheme.primary;
    final timeText = Text(
      message.formattedTime,
      style: TextStyle(fontSize: 10, color: timeColor),
    );
    final timeLabel = realtime == null || !isLocal
        ? timeText
        : Tooltip(
            message: switch (realtime.status) {
              RealtimeTextStatus.sent => l10n.gotifyTextSent,
              RealtimeTextStatus.sending => l10n.gotifyTextSending,
              RealtimeTextStatus.failed ||
              RealtimeTextStatus.uncertain => _realtimeFailureLabel(
                realtime.failure ?? RealtimeTextFailure.sendFailed,
                l10n,
              ),
              RealtimeTextStatus.received => '',
            },
            child: timeText,
          );
    final senderName = message.senderName.trim();
    final senderInitial = senderName.isNotEmpty
        ? senderName[0].toUpperCase()
        : '?';

    // Measure if time fits on the same line as the text
    final bubbleMaxWidth =
        MediaQuery.of(context).size.width * 0.75 - 24; // padding
    final painter = TextPainter(
      text: TextSpan(text: displayContent, style: messageStyle),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    final timeInline = painter.width + 40 <= bubbleMaxWidth;

    return Padding(
      key: key,
      padding: const EdgeInsets.only(bottom: 8),
      child: Opacity(
        opacity: isDeleting ? 0.4 : 1.0,
        child: Row(
          mainAxisAlignment: showRight
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (showLeft) ...[
              CircleAvatar(
                radius: 14,
                backgroundColor: isLocal
                    ? colorScheme.primary
                    : colorScheme.secondary,
                child: Text(
                  senderInitial,
                  style: const TextStyle(fontSize: 12, color: Colors.white),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: GestureDetector(
                key: ValueKey('text-message-bubble-${message.id}'),
                onTap: () => _copyMessage(message.content, l10n),
                onLongPress: widget.realtime
                    ? null
                    : () => _markForDeletion(message, l10n),
                child: Container(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.of(context).size.width * 0.75,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: isLocal
                        ? colorScheme.primary
                        : colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(16),
                      topRight: const Radius.circular(16),
                      bottomLeft: Radius.circular(showRight ? 16 : 4),
                      bottomRight: Radius.circular(showRight ? 4 : 16),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!needsExpand || isExpanded)
                        timeInline && !displayContent.contains('\n')
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  Flexible(
                                    child: RichText(
                                      text: TextSpan(
                                        style: messageStyle,
                                        children: urls.isNotEmpty
                                            ? _buildInlineSpans(
                                                displayContent,
                                                urls,
                                                textColor,
                                                linkColor,
                                                l10n,
                                                isLocal: isLocal,
                                                colorScheme: colorScheme,
                                              )
                                            : [TextSpan(text: displayContent)],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  timeLabel,
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  RichText(
                                    text: TextSpan(
                                      style: messageStyle,
                                      children: urls.isNotEmpty
                                          ? _buildInlineSpans(
                                              displayContent,
                                              urls,
                                              textColor,
                                              linkColor,
                                              l10n,
                                              isLocal: isLocal,
                                              colorScheme: colorScheme,
                                            )
                                          : [TextSpan(text: displayContent)],
                                    ),
                                  ),
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: timeLabel,
                                  ),
                                ],
                              )
                      else
                        Text(displayContent, style: messageStyle),
                      if (needsExpand && !isExpanded)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: GestureDetector(
                            onTap: () => setState(
                              () => _expandedMessages.add(message.id),
                            ),
                            child: Row(
                              children: [
                                Text(
                                  l10n.expandText,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: linkColor,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const Spacer(),
                                timeLabel,
                              ],
                            ),
                          ),
                        ),
                      if (realtime?.status == RealtimeTextStatus.failed ||
                          realtime?.status == RealtimeTextStatus.uncertain)
                        TextButton.icon(
                          key: ValueKey('text-message-retry-${message.id}'),
                          onPressed: canRetry
                              ? () => ref
                                    .read(textSendControllerProvider)
                                    .retry(message.id)
                              : null,
                          style: TextButton.styleFrom(
                            foregroundColor: linkColor,
                            padding: EdgeInsets.zero,
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: const Icon(Icons.refresh, size: 12),
                          label: Text(
                            l10n.retry,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      if (needsExpand && isExpanded)
                        GestureDetector(
                          onTap: () => setState(
                            () => _expandedMessages.remove(message.id),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              l10n.collapseText,
                              style: TextStyle(
                                fontSize: 12,
                                color: linkColor,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (showRight) ...[
              const SizedBox(width: 8),
              CircleAvatar(
                radius: 14,
                backgroundColor: colorScheme.primary,
                child: Text(
                  localName.trim().isNotEmpty
                      ? localName.trim()[0].toUpperCase()
                      : '?',
                  style: const TextStyle(fontSize: 12, color: Colors.white),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _truncateContent(String content) {
    final lines = content.split('\n');
    if (lines.length > 6) {
      return '${lines.take(6).join('\n')}...';
    }
    if (content.length > 300) {
      return '${content.substring(0, 300)}...';
    }
    return content;
  }

  List<InlineSpan> _buildInlineSpans(
    String content,
    List<String> urls,
    Color textColor,
    Color linkColor,
    AppLocalizations l10n, {
    required bool isLocal,
    required ColorScheme colorScheme,
  }) {
    final spans = <InlineSpan>[];
    int searchStart = 0;

    for (final url in urls) {
      final urlIndex = content.indexOf(url, searchStart);
      if (urlIndex == -1) continue;

      // Text before this URL
      if (urlIndex > searchStart) {
        spans.add(
          TextSpan(
            text: content.substring(searchStart, urlIndex),
            style: TextStyle(color: textColor),
          ),
        );
      }

      // URL text
      spans.add(
        TextSpan(
          text: url,
          style: TextStyle(
            color: linkColor,
            decoration: TextDecoration.underline,
          ),
        ),
      );

      // Open button
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.only(left: 4),
            child: TextButton(
              onPressed: () => _openUrl(url, l10n),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                backgroundColor: isLocal
                    ? Colors.white.withAlpha(30)
                    : colorScheme.primary.withAlpha(20),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              child: Text(
                l10n.openLink,
                style: TextStyle(
                  color: linkColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 11,
                ),
              ),
            ),
          ),
        ),
      );

      searchStart = urlIndex + url.length;
    }

    // Remaining text after last URL
    if (searchStart < content.length) {
      spans.add(
        TextSpan(
          text: content.substring(searchStart),
          style: TextStyle(color: textColor),
        ),
      );
    }

    return spans;
  }

  Future<void> _copyMessage(String content, AppLocalizations l10n) async {
    await ref.read(textClipboardServiceProvider).writeText(content);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.copiedToClipboard),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  void _markForDeletion(TextMessage message, AppLocalizations l10n) {
    final sourceId = ref.read(activeTextEndpointProvider)?.id;
    setState(() => _deletingMessages.add(message.id));

    final cachedContent = message.content;

    ref.read(messageHistoryProvider.notifier).deleteMessages({message.id}).then(
      (success) {
        if (mounted && success) {
          setState(() => _deletingMessages.remove(message.id));
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.messageMarkedForDeletion),
              duration: const Duration(seconds: 2),
              action: SnackBarAction(
                label: l10n.undo,
                onPressed: () {
                  if (!mounted ||
                      ref.read(activeTextEndpointProvider)?.id != sourceId) {
                    return;
                  }
                  ref.read(textSendControllerProvider).send(cachedContent);
                },
              ),
            ),
          );
        } else if (mounted) {
          setState(() => _deletingMessages.remove(message.id));
        }
      },
    );
  }

  Future<void> _openUrl(String url, AppLocalizations l10n) async {
    final fixed = url.startsWith('http://') || url.startsWith('https://')
        ? url
        : 'https://$url';
    final uri = Uri.parse(fixed);
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.couldNotOpenLink),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.errorOpeningLink(e.toString())),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _openExpandedTextEditor(bool canSync) async {
    if (_isExpandedEditorOpen) return;
    setState(() => _isExpandedEditorOpen = true);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    _focusNode.unfocus();

    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => _ExpandedTextEditor(
          controller: _textController,
          focusNode: _expandedFocusNode,
          isRealtime: widget.realtime,
          canSend: canSync,
          onSend: _sendMessage,
          onClose: () => Navigator.of(dialogContext).pop(),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isExpandedEditorOpen = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _focusNode.requestFocus();
        });
      }
    }
  }

  Widget _buildInputArea(
    bool canSync,
    bool isSending,
    AppLocalizations l10n,
    bool globalSync,
  ) {
    if (_isExpandedEditorOpen) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: Theme.of(context).colorScheme.outline.withAlpha(30),
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_clipboardAutoSend.isActive)
            Tooltip(
              message: l10n.clipboardAutoSendHint,
              child: TextButton.icon(
                onPressed: _clipboardAutoSend.stop,
                icon: const Icon(Icons.sync, size: 16),
                label: Text(l10n.stopClipboardAutoSend),
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: TextField(
                  key: ValueKey(
                    widget.realtime ? 'gotify-text-input' : 'webdav-text-input',
                  ),
                  controller: _textController,
                  focusNode: _focusNode,
                  maxLines: 4,
                  minLines: 1,
                  textInputAction: TextInputAction.send,
                  decoration: InputDecoration(
                    hintText: l10n.typeAMessage,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide.none,
                    ),
                    filled: true,
                    fillColor: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                  ),
                  onSubmitted:
                      canSync &&
                          !isSending &&
                          _textController.text.trim().isNotEmpty
                      ? (_) => _sendMessage()
                      : null,
                ),
              ),
              IconButton(
                key: const ValueKey('text-editor-expand'),
                onPressed: () => _openExpandedTextEditor(canSync),
                icon: const Icon(Icons.open_in_full),
                tooltip: l10n.expandTextEditor,
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: canSync && !isSending ? _sendClipboard : null,
                icon: const Icon(Icons.content_paste),
                tooltip: l10n.sendClipboardContent,
              ),
              IconButton(
                key: const ValueKey('clipboard-auto-send-toggle'),
                onPressed:
                    !globalSync &&
                        (_clipboardAutoSend.isActive ||
                            (canSync && widget.isActive))
                    ? _toggleClipboardAutoSend
                    : null,
                isSelected: _clipboardAutoSend.isActive,
                selectedIcon: const Icon(Icons.sync),
                icon: const Icon(Icons.sync_disabled),
                style: IconButton.styleFrom(
                  backgroundColor: _clipboardAutoSend.isActive
                      ? Theme.of(context).colorScheme.primaryContainer
                      : null,
                ),
                tooltip: globalSync
                    ? l10n.clipboardSyncExclusive
                    : _clipboardAutoSend.isActive
                    ? l10n.stopClipboardAutoSend
                    : l10n.startClipboardAutoSend,
              ),
              const SizedBox(width: 4),
              SizedBox(
                width: 44,
                height: 44,
                child: IconButton(
                  key: ValueKey(
                    widget.realtime ? 'gotify-text-send' : 'webdav-text-send',
                  ),
                  onPressed:
                      canSync &&
                          !isSending &&
                          _textController.text.trim().isNotEmpty
                      ? _sendMessage
                      : null,
                  icon: isSending
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _toggleClipboardAutoSend() {
    if (_clipboardAutoSend.isActive) {
      _clipboardAutoSend.stop();
      return;
    }
    if (!ref.read(clipboardSyncEnabledProvider)) _clipboardAutoSend.start();
  }

  Future<void> _sendMessage() async {
    if (ref.read(textSendingProvider)) return;
    final draft = _textController.text;
    final text = widget.realtime ? draft : draft.trim();
    if (text.trim().isEmpty) return;
    final sent = await ref.read(textSendControllerProvider).send(text);
    if (!mounted) return;
    // Both transports keep failed drafts and never erase edits made in flight.
    if (sent && _textController.text == draft) {
      _textController.clear();
    }
    if (_isExpandedEditorOpen) {
      _expandedFocusNode.requestFocus();
    } else {
      _focusNode.requestFocus();
    }
  }

  Future<void> _sendClipboard() async {
    final text = await ref.read(textClipboardServiceProvider).readText();
    if (!mounted ||
        text == null ||
        text.trim().isEmpty ||
        ref.read(textSendingProvider)) {
      return;
    }

    await ref.read(textSendControllerProvider).send(text);
  }
}

class _ExpandedTextEditor extends ConsumerWidget {
  const _ExpandedTextEditor({
    required this.controller,
    required this.focusNode,
    required this.isRealtime,
    required this.canSend,
    required this.onSend,
    required this.onClose,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool isRealtime;
  final bool canSend;
  final VoidCallback onSend;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final isSending = ref.watch(textSendingProvider);

    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            key: const ValueKey('text-editor-restore'),
            onPressed: onClose,
            icon: const Icon(Icons.close_fullscreen),
            tooltip: l10n.restoreTextEditor,
          ),
          title: Text(l10n.editText),
          actions: [
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) => IconButton(
                key: const ValueKey('expanded-text-send'),
                onPressed: canSend && !isSending && value.text.trim().isNotEmpty
                    ? onSend
                    : null,
                icon: isSending
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send),
                tooltip: l10n.sendText,
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: TextField(
              key: ValueKey(
                isRealtime
                    ? 'expanded-gotify-text-editor'
                    : 'expanded-webdav-text-editor',
              ),
              controller: controller,
              focusNode: focusNode,
              autofocus: true,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              minLines: null,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              decoration: InputDecoration(
                hintText: l10n.typeAMessage,
                alignLabelWithHint: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                contentPadding: const EdgeInsets.all(16),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
