import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/config/api_config.dart';
import '../../../../core/diagnostics/app_diagnostics.dart';
import '../../../../core/network/chat/chat_connection.dart';
import '../../../../core/services/secure_storage_service.dart';
import '../../data/entities/chat_message.dart';
import '../../data/entities/chat_session.dart';
import '../../data/repositories/chat_history_service.dart';

part 'chat_history.dart';
part 'chat_messages.dart';
part 'chat_transport_session.dart';

class ChatbotProvider extends ChangeNotifier {
  ChatbotProvider({
    required this._storage,
    ChatHistoryService? history,
    String? initialOwner,
    ChatConnector? connector,
    this.authorizeConnection,
    // Server REPLY_TIMEOUT_MS (330 s, elyrii_server/modules/chat/chat-delivery.ts)
    // plus a margin: a slow reply or the server's own timeout error arrives first.
    this._replyTimeout = const Duration(seconds: 340),
  }) : _history = history ?? ChatHistoryService(),
       _ownsHistory = history == null,
       _connector = connector ?? openChatConnection {
    ready = initialOwner == null
        ? synchronizeAccount(openLatest: false)
        : onUserChanged(initialOwner, openLatest: false);
  }
  final SecureStorageService _storage;
  final ChatHistoryService _history;
  final bool _ownsHistory;
  final ChatConnector _connector;
  final Future<void> Function()? authorizeConnection;
  final Duration _replyTimeout;
  Future<bool> _lastMessageWrite = Future.value(true);
  final _messages = _ConversationMessages();
  final List<ChatSession> _sessions = [];
  late final List<ChatSession> _sessionView = UnmodifiableListView(_sessions);
  final Map<String, _PendingReply> _pendingReplies = {};
  final Set<String> _deleted = {};
  final Map<String, int> _typingTurns = {};
  ChatSession? _activeSession;
  String? _owner;
  int _generation = 0;
  int _selection = 0;
  ChatSession? _sessionCursor;
  bool _disposed = false;
  bool _loadingOlder = false;
  bool _loadingSessions = false;
  bool _loadingSession = false;
  bool _hasMoreMessages = false;
  bool _hasMoreSessions = false;
  bool _hasLegacyHistory = false;
  String? _error;
  String? _connectionError;
  ChatConnection? _socket;
  Future<void>? _connecting;
  int _connectionRevision = 0;
  Future<void> _writes = Future.value();
  int _ownerRequest = 0;
  Future<void> _accountBinding = Future.value();
  Future<void>? _ownerLookup;
  bool _loadingInitialHistory = false;
  Future<void>? _historyRefresh;
  late Future<void> ready;

  List<ChatMessage> get messages => _messages.view;
  int? messageIndex(String id) => _messages.indexOf(id);
  List<ChatSession> get conversations => _sessionView;
  String? get activeSessionId => _activeSession?.id;
  bool _isTypingIn(String? sessionId) =>
      _pendingReplies.values.any((pending) => pending.session.id == sessionId);
  bool get isTyping => _isTypingIn(activeSessionId);
  int get typingTurn => _typingTurns[activeSessionId] ?? 0;
  bool get loadingSession => _loadingSession;
  bool get isConnected => _socket != null;
  bool get hasMoreMessages => _hasMoreMessages;
  bool get hasMoreSessions => _hasMoreSessions;
  bool get loadingOlder => _loadingOlder;
  bool get hasLegacyHistory => _hasLegacyHistory;
  String? get error => _error;
  bool get loadingHistory => _loadingInitialHistory || _historyRefresh != null;
  Future<void> get flushed => _writes;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> synchronizeAccount({bool openLatest = true}) {
    final request = ++_ownerRequest;
    late final Future<void> lookup;
    lookup = _storage
        .getUserId()
        .then<void>((owner) {
          if (_disposed || request != _ownerRequest) return;
          unawaited(
            _bindAccount(owner ?? 'local-guest', openLatest: openLatest),
          );
        })
        .whenComplete(() {
          if (identical(_ownerLookup, lookup)) _ownerLookup = null;
        });
    _ownerLookup = lookup;
    return ready = lookup.then((_) => _accountBinding);
  }

  Future<void> onUserChanged(String? owner, {bool openLatest = true}) {
    ++_ownerRequest;
    _ownerLookup = null;
    return ready = _bindAccount(owner ?? 'local-guest', openLatest: openLatest);
  }

  Future<void> loadMoreSessions() async {
    final binding = ready;
    await binding;
    if (!_isCurrentBinding(binding)) return;
    if (_loadingSessions || !_hasMoreSessions) return;
    _loadingSessions = true;
    final generation = _generation;
    try {
      await _writes;
      if (_disposed || generation != _generation) return;
      final cursor = _sessionCursor;
      final page = await _history.sessions(_owner!, before: cursor);
      if (!identical(cursor, _sessionCursor)) return;
      if (_disposed || generation != _generation) return;
      if (page.isNotEmpty) _sessionCursor = page.last;
      final ids = _sessions.map((s) => s.id).toSet();
      _sessions.addAll(
        page.where((s) => !ids.contains(s.id) && !_deleted.contains(s.id)),
      );
      _hasMoreSessions = page.length == ChatHistoryService.pageSize;
    } catch (_) {
      if (generation == _generation) {
        _error = 'Impossible de charger les conversations.';
      }
    } finally {
      if (generation == _generation) {
        _loadingSessions = false;
        _notify();
      }
    }
  }

  Future<bool> loadSession(String sessionId) async {
    final binding = ready;
    await binding;
    if (!_isCurrentBinding(binding) || _deleted.contains(sessionId)) {
      return false;
    }
    final session = _sessions.where((s) => s.id == sessionId).firstOrNull;
    if (session == null) return false;
    try {
      await _selectSession(session);
      return _isCurrentBinding(binding) &&
          !_loadingSession &&
          activeSessionId == sessionId;
    } catch (_) {
      if (!_isCurrentBinding(binding)) return false;
      _error = 'Impossible de charger cette conversation.';
      _notify();
      return false;
    }
  }

  Future<void> loadOlderMessages() async {
    if (_loadingSession ||
        _loadingOlder ||
        !_hasMoreMessages ||
        messages.isEmpty) {
      return;
    }
    _loadingOlder = true;
    _notify();
    final selection = _selection;
    final generation = _generation;
    try {
      final page = await _history.messages(
        _owner!,
        _activeSession!.id,
        beforeId: messages.first.id,
      );
      if (_disposed || generation != _generation || selection != _selection) {
        return;
      }
      _messages.prepend(_restoreDelivery(_activeSession!.id, page));
      _hasMoreMessages =
          page.length == ChatHistoryService.pageSize &&
          messages.length < _activeSession!.messageCount;
    } catch (_) {
      if (generation == _generation && selection == _selection) {
        _error = 'Impossible de charger les messages précédents.';
      }
    } finally {
      if (generation == _generation && selection == _selection) {
        _loadingOlder = false;
        _notify();
      }
    }
  }

  Future<bool> sendMessage(String content) async {
    final text = content.trim();
    if (_disposed || _loadingSession || text.isEmpty) return false;
    if (text.length > 16000) {
      _error = 'Ton message dépasse 16 000 caractères. Envoie-le en plusieurs parties.';
      _notify();
      return false;
    }
    final originBeforeLookup = activeSessionId;
    final ownerRequest = _ownerRequest;
    final lookup = _ownerLookup;
    if (lookup != null) await lookup;
    if (_disposed ||
        _owner == null ||
        ownerRequest != _ownerRequest ||
        _loadingSession ||
        (originBeforeLookup != null && originBeforeLookup != activeSessionId)) {
      return false;
    }
    final generation = _generation;
    _error = null;
    final message = ChatMessage.user(text);
    final origin = _appendMessage(
      message,
      _activeSession ?? ChatSession.create(),
    );
    final saved = _lastMessageWrite;
    _notify();
    if (!await saved) {
      if (generation == _generation) {
        if (activeSessionId == origin.id) _messages.remove(message.id);
        final index = _sessions.indexWhere((value) => value.id == origin.id);
        if (index >= 0) {
          final reverted = _sessions[index].copyWith(
            messageCount: _sessions[index].messageCount - 1,
          );
          _sessions[index] = reverted;
          if (activeSessionId == origin.id) _activeSession = reverted;
        }
        _notify();
      }
      return false;
    }
    if (_disposed ||
        generation != _generation ||
        _deleted.contains(origin.id)) {
      return true;
    }
    await _dispatch(message, origin, message.id, generation);
    return true;
  }

  Future<void> retryMessage(String id) async {
    final index = messageIndex(id);
    if (index == null) return;
    final message = messages[index];
    final session = _activeSession;
    if (session == null ||
        !message.isUser ||
        message.delivery != MessageDelivery.failed ||
        _loadingSession) {
      return;
    }
    _error = null;
    _setDelivery(message, session, MessageDelivery.pending);
    _notify();
    await _dispatch(message, session, const Uuid().v4(), _generation);
  }

  Future<void> startNewConversation() async {
    final lookup = _ownerLookup;
    if (lookup != null) await lookup;
    if (_disposed || _owner == null) return;
    _selection++;
    _loadingOlder = false;
    _loadingSession = false;
    _activeSession = ChatSession.create();
    _messages.clear();
    _hasMoreMessages = false;
    _error = null;
    _notify();
  }

  Future<void> refreshHistory() async {
    final lookup = _ownerLookup;
    if (lookup != null) await lookup;
    if (_disposed || _owner == null) return;
    if (_loadingInitialHistory) return _accountBinding;
    final inFlight = _historyRefresh;
    if (inFlight != null) return inFlight;
    late final Future<void> request;
    request = _refreshHistory().whenComplete(() {
      if (identical(_historyRefresh, request)) {
        _historyRefresh = null;
        _notify();
      }
    });
    _historyRefresh = request;
    _notify();
    return request;
  }

  Future<void> deleteSession(String sessionId) async {
    final binding = ready;
    await binding;
    if (!_isCurrentBinding(binding)) return;
    final owner = _owner!;
    final generation = _generation;
    _deleted.add(sessionId);
    _typingTurns.remove(sessionId);
    for (final id
        in _pendingReplies.entries
            .where((entry) => entry.value.session.id == sessionId)
            .map((entry) => entry.key)
            .toList()) {
      _pendingReplies.remove(id)?.timer.cancel();
    }
    _selection++;
    _loadingOlder = false;
    _loadingSession = false;
    await _writes;
    try {
      if (_disposed || generation != _generation) return;
      await _history.delete(owner, sessionId);
      if (_disposed || generation != _generation) return;
      _sessions.removeWhere((s) => s.id == sessionId);
      if (_activeSession?.id == sessionId) await startNewConversation();
    } catch (_) {
      if (generation == _generation) {
        _deleted.remove(sessionId);
        _error = 'La suppression a échoué. Réessaie.';
      }
    }
    _notify();
  }

  Future<void> importLegacyHistory() async {
    final binding = ready;
    await binding;
    if (!_isCurrentBinding(binding)) return;
    final owner = _owner!;
    final generation = _generation;
    try {
      await _writes;
      if (_disposed || generation != _generation) return;
      await _history.importLegacy(owner);
      final sessions = await _history.sessions(owner);
      if (_disposed || generation != _generation) return;
      _sessions
        ..clear()
        ..addAll(sessions);
      _sessionCursor = sessions.lastOrNull;
      _hasMoreSessions = sessions.length == ChatHistoryService.pageSize;
      _hasLegacyHistory = false;
      _error = null;
    } catch (_) {
      if (generation != _generation) return;
      _error = 'Import impossible. L’ancien historique a été conservé.';
    }
    _notify();
  }

  Future<void> disconnect() async {
    _connectionEnded();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _clearPending();
    _releaseSocket();
    if (_ownsHistory) unawaited(_writes.then((_) => _history.close()));
    super.dispose();
  }
}

class _PendingReply {
  const _PendingReply(this.message, this.session, this.timer);
  final ChatMessage message;
  final ChatSession session;
  final Timer timer;
}
