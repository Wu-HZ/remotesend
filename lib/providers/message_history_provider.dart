import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/server_config.dart';
import '../models/text_message.dart';
import '../services/webdav_service.dart';
import 'config_provider.dart';
import 'gotify_provider.dart';
import 'webdav_provider.dart';

final selectedDateProvider = StateProvider<String>((ref) => _today());
String _today() {
  final now = DateTime.now();
  return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
}

class MessageHistoryState {
  final List<TextMessage> messages;
  final List<String> availableDates;
  final bool isLoading;
  final bool isSending;
  final String? error;
  const MessageHistoryState({
    this.messages = const [],
    this.availableDates = const [],
    this.isLoading = false,
    this.isSending = false,
    this.error,
  });
  MessageHistoryState copyWith({
    List<TextMessage>? messages,
    List<String>? availableDates,
    bool? isLoading,
    bool? isSending,
    String? error,
  }) => MessageHistoryState(
    messages: messages ?? this.messages,
    availableDates: availableDates ?? this.availableDates,
    isLoading: isLoading ?? this.isLoading,
    isSending: isSending ?? this.isSending,
    error: error,
  );
}

class MessageHistoryNotifier extends StateNotifier<MessageHistoryState> {
  MessageHistoryNotifier(this._webDavService, this._ref)
    : super(const MessageHistoryState()) {
    _ref.listen<ServerConfig?>(activeTextServerProvider, (previous, next) {
      if (_identity(previous) == _identity(next)) return;
      ++_source;
      ++_view;
      ++_dates;
      state = const MessageHistoryState();
    });
  }
  final WebDavService _webDavService;
  final Ref _ref;
  int _source = 0, _view = 0, _dates = 0, _writes = 0;
  Future<void> _writeTail = Future.value();
  String _identity(ServerConfig? s) =>
      s == null ? '' : jsonEncode([s.id, s.serverUrl, s.username, s.password]);
  List<TextMessage> _decode(String content, String name) =>
      (jsonDecode(content) as List)
          .map(
            (json) => TextMessage.fromJson(
              Map<String, dynamic>.from(json as Map),
              localName: name,
            ),
          )
          .toList()
        ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
  bool _current(int source, int view, String date) =>
      mounted &&
      source == _source &&
      view == _view &&
      _ref.read(selectedDateProvider) == date;

  Future<void> loadMessagesForDate(String date) async {
    final source = _source, view = ++_view;
    final service = _webDavService.snapshot();
    state = state.copyWith(isLoading: true);
    try {
      final result = await service.readMessagesFile(date);
      if (!_current(source, view, date)) return;
      if (result.isFailure) {
        state = state.copyWith(
          isLoading: false,
          error: result.error?.userMessage,
        );
      } else {
        state = state.copyWith(
          messages: _decode(
            result.data ?? '[]',
            _ref.read(configProvider).valueOrNull?.localName ?? 'Me',
          ),
          isLoading: false,
        );
      }
    } catch (error) {
      if (_current(source, view, date)) {
        state = state.copyWith(
          isLoading: false,
          error: 'Failed to load messages: $error',
        );
      }
    }
  }

  Future<void> loadAvailableDates() async {
    final source = _source, request = ++_dates;
    try {
      final result = await _webDavService.snapshot().listMessageDates();
      if (!mounted ||
          source != _source ||
          request != _dates ||
          result.isFailure) {
        return;
      }
      final dates = List<String>.of(result.data ?? []);
      if (!dates.contains(_today())) dates.insert(0, _today());
      state = state.copyWith(availableDates: dates);
    } catch (_) {
      /* Keep the last successful list. */
    }
  }

  Future<void> initialize() => refresh();
  Future<void> refresh() async {
    final date = _today();
    _ref.read(selectedDateProvider.notifier).state = date;
    await loadMessagesForDate(date);
    if (mounted) await loadAvailableDates();
  }

  Future<List<TextMessage>?> refreshFromRemoteChange(
    String date, {
    WebDavService? serviceOverride,
    bool updateUi = true,
  }) async {
    final source = _source;
    final selected = updateUi && _ref.read(selectedDateProvider) == date;
    final view = selected ? ++_view : _view;
    final service = (serviceOverride ?? _webDavService).snapshot();
    if (selected) state = state.copyWith(isLoading: true);
    try {
      final result = await service.readMessagesFile(date);
      if (!mounted) return null;
      if (result.isFailure) {
        if (selected && _current(source, view, date)) {
          state = state.copyWith(
            isLoading: false,
            error: result.error?.userMessage,
          );
        }
        return null;
      }
      final messages = _decode(
        result.data ?? '[]',
        _ref.read(configProvider).valueOrNull?.localName ?? 'Me',
      );
      if (selected && _current(source, view, date)) {
        state = state.copyWith(messages: messages, isLoading: false);
      }
      if (updateUi && source == _source) unawaited(loadAvailableDates());
      return messages;
    } catch (error) {
      if (selected && _current(source, view, date)) {
        state = state.copyWith(
          isLoading: false,
          error: 'Failed to load messages: $error',
        );
      }
      return null;
    }
  }

  Future<bool> sendMessage(String content) {
    if (content.trim().isEmpty) return Future.value(false);
    final name = _ref.read(configProvider).valueOrNull?.localName ?? 'Me';
    final message = TextMessage.local(
      content: content.trim(),
      senderName: name,
    );
    return _change((rows) {
      if (!rows.any((row) => (row as Map)['id'] == message.id)) {
        rows.add(message.toJson());
      }
      return rows;
    }, newMessageId: message.id);
  }

  Future<bool> deleteMessages(Set<String> messageIds) {
    if (messageIds.isEmpty) return Future.value(true);
    if (_ref.read(selectedDateProvider) != _today()) return Future.value(false);
    final ids = Set<String>.of(messageIds);
    return _change(
      (rows) => rows..removeWhere((row) => ids.contains((row as Map)['id'])),
    );
  }

  Future<bool> _change(
    List<dynamic> Function(List<dynamic>) change, {
    String? newMessageId,
  }) {
    final source = _source, date = _today();
    final config = _ref.read(configProvider).valueOrNull;
    final server = config?.activeTextServer;
    final service = _webDavService.snapshot();
    ++_writes;
    state = state.copyWith(isSending: true);
    final result = Completer<bool>();
    _writeTail = _writeTail.then((_) async {
      try {
        final write = await service.mutateMessages(date, (rows) {
          // Validate the existing history before ANY write, including deletes.
          _decode(jsonEncode(rows), config?.localName ?? 'Me');
          return change(rows);
        });
        if (write.isFailure) {
          if (mounted && source == _source) {
            state = state.copyWith(
              error: write.error?.userMessage ?? 'Failed to sync message',
            );
          }
          result.complete(false);
          return;
        }
        if (mounted &&
            source == _source &&
            _ref.read(selectedDateProvider) == date) {
          ++_view; // A pre-write GET may not replace this committed version.
          state = state.copyWith(
            messages: _decode(write.data!, config?.localName ?? 'Me'),
            isLoading: false,
          );
        }
        if (mounted && server != null) {
          // Persistence success is independent of transient notification failure.
          unawaited(_notify(server, date, newMessageId));
        }
        result.complete(true);
      } catch (error) {
        if (mounted && source == _source) {
          state = state.copyWith(error: 'Failed to sync message: $error');
        }
        result.complete(false);
      } finally {
        --_writes;
        if (mounted) {
          state = state.copyWith(isSending: _writes > 0, error: state.error);
        }
      }
    });
    return result.future;
  }

  Future<void> _notify(ServerConfig server, String date, String? id) async {
    try {
      await _ref
          .read(gotifyProvider.notifier)
          .publishTextChanged(server: server, date: date, newMessageId: id);
    } catch (_) {
      /* Gotify owns notification retry. */
    }
  }

  void clearError() => state = state.copyWith();
}

final messageHistoryProvider =
    StateNotifierProvider<MessageHistoryNotifier, MessageHistoryState>(
      (ref) =>
          MessageHistoryNotifier(ref.watch(webDavTextServiceProvider), ref),
    );
final localNameProvider = Provider<String>(
  (ref) => ref.watch(configProvider).valueOrNull?.localName ?? 'Me',
);
