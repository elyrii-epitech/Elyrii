part of 'chatbot_provider.dart';

extension _ChatHistory on ChatbotProvider {
  Future<void> _bindAccount(String owner, {required bool openLatest}) {
    if (_disposed || owner == _owner) return _accountBinding;
    return _accountBinding = _synchronizeAccount(owner, openLatest: openLatest);
  }

  Future<void> _synchronizeAccount(
    String owner, {
    required bool openLatest,
  }) async {
    final generation = ++_generation;
    final selection = ++_selection;
    _loadingInitialHistory = true;
    _loadingSessions = false;
    _loadingOlder = false;
    _historyRefresh = null;
    _loadingSession = false;
    _owner = owner;
    _messages.clear();
    _sessions.clear();
    _clearPending();
    _deleted.clear();
    _typingTurns.clear();
    _hasLegacyHistory = false;
    _activeSession = ChatSession.create();
    _hasMoreMessages = false;
    _hasMoreSessions = false;
    _sessionCursor = null;
    _error = null;
    await disconnect();
    try {
      await _writes;
      if (_disposed || generation != _generation) return;
      final sessions = await _history.sessions(owner);
      if (_disposed || generation != _generation) return;
      final legacy = await _history.hasLegacyHistory();
      if (_disposed || generation != _generation) return;
      final currentIds = _sessions.map((session) => session.id).toSet();
      _sessions.addAll(
        sessions.where(
          (session) =>
              !currentIds.contains(session.id) &&
              !_deleted.contains(session.id),
        ),
      );
      _sessionCursor = sessions.lastOrNull;
      _hasMoreSessions = sessions.length == ChatHistoryService.pageSize;
      _hasLegacyHistory = legacy;
      if (openLatest &&
          selection == _selection &&
          messages.isEmpty &&
          _sessions.isNotEmpty) {
        await _selectSession(_sessions.first);
      }
    } catch (e) {
      if (generation == _generation) {
        _error = 'Impossible de charger l’historique local.';
      }
      AppDiagnostics.record('chat_history_load_failed', e);
    } finally {
      if (generation == _generation) {
        _loadingInitialHistory = false;
        _notify();
      }
    }
  }

  bool _isCurrentBinding(Future<void> binding) =>
      !_disposed && identical(binding, ready) && _owner != null;

  // Only an active attempt can still receive a frame on this socket. After
  // restart, an unanswered message must remain retryable without a live timer.
  List<ChatMessage> _restoreDelivery(String sessionId, List<ChatMessage> page) {
    final waiting = {
      for (final attempt in _pendingReplies.values)
        if (attempt.session.id == sessionId) attempt.message.id,
    };
    return [
      for (final message in page)
        if (message.isUser && message.delivery != MessageDelivery.delivered)
          message.withDelivery(
            waiting.contains(message.id)
                ? MessageDelivery.pending
                : MessageDelivery.failed,
          )
        else
          message,
    ];
  }

  Future<void> _selectSession(ChatSession session) async {
    final selection = ++_selection;
    final generation = _generation;
    final owner = _owner!;
    _loadingSession = true;
    _loadingOlder = false;
    _error = null;
    _notify();
    try {
      List<ChatMessage> page;
      while (true) {
        final writes = _writes;
        await writes;
        page = await _history.messages(owner, session.id);
        if (_disposed || selection != _selection || generation != _generation) {
          return;
        }
        if (identical(writes, _writes)) break;
      }
      _activeSession =
          _sessions.where((s) => s.id == session.id).firstOrNull ?? session;
      _messages.replace(_restoreDelivery(session.id, page));
      _hasMoreMessages = page.length < _activeSession!.messageCount;
    } catch (_) {
      if (generation == _generation && selection == _selection) rethrow;
    } finally {
      if (selection == _selection && generation == _generation) {
        _loadingSession = false;
        _notify();
      }
    }
  }

  Future<bool> _queue(
    Future<void> Function() write, {
    required String sessionId,
  }) {
    final generation = _generation;
    final task = _writes
        .then((_) => write())
        .then(
          (_) => true,
          onError: (Object error) {
            if (!_disposed && generation == _generation) {
              AppDiagnostics.record('chat_history_save_failed', error);
              if (sessionId == activeSessionId) {
                _error = 'La sauvegarde locale a échoué. Garde cette conversation ouverte.';
                _notify();
              }
            }
            return false;
          },
        );
    _writes = task.then<void>((_) {});
    return task;
  }

  Future<void> _refreshHistory() async {
    final generation = _generation;
    final selection = _selection;
    if (_disposed || _pendingReplies.isNotEmpty) return;
    try {
      final owner = _owner!;
      final writes = _writes;
      await writes;
      if (_disposed || generation != _generation) return;
      final sessions = await _history.sessions(owner);
      if (_disposed ||
          generation != _generation ||
          selection != _selection ||
          !identical(writes, _writes) ||
          _pendingReplies.isNotEmpty) {
        return;
      }
      _sessions
        ..clear()
        ..addAll(sessions);
      _sessionCursor = sessions.lastOrNull;
      _hasMoreSessions = sessions.length == ChatHistoryService.pageSize;
      _error = null;
      _notify();
    } catch (_) {
      if (generation == _generation && selection == _selection) {
        _error = 'Impossible de charger les conversations.';
        _notify();
      }
    }
  }
}
