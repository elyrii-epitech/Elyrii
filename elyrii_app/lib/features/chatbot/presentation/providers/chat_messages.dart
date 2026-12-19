part of 'chatbot_provider.dart';

extension _ChatMessages on ChatbotProvider {
  void _receive(Object? data) {
    Object? frame;
    try {
      frame = jsonDecode(data.toString());
    } catch (_) {
      frame = null;
    }
    if (frame is! Map ||
        (frame['type'] != 'reply' && frame['type'] != 'error') ||
        frame['requestId'] is! String ||
        frame['conversationId'] is! String ||
        frame['message'] is! String) {
      _failAll('Le chat est temporairement indisponible.');
      return;
    }
    final requestId = frame['requestId'] as String;
    final pending = _pendingReplies[requestId];
    if (pending == null || pending.session.id != frame['conversationId']) {
      return;
    }
    if (frame['type'] == 'error') {
      _fail(requestId, 'La réponse a échoué. Tu peux réessayer ce message.');
      return;
    }
    _pendingReplies.remove(requestId);
    pending.timer.cancel();
    if (!_deleted.contains(pending.session.id)) {
      _setDelivery(pending.message, pending.session, MessageDelivery.delivered);
      final id = frame['messageId'];
      final timestamp = DateTime.tryParse(frame['createdAt']?.toString() ?? '');
      _appendMessage(
        id is String && timestamp != null
            ? ChatMessage(
                id: id,
                content: frame['message'] as String,
                isUser: false,
                timestamp: timestamp,
              )
            : ChatMessage.ai(frame['message'] as String),
        pending.session,
      );
      if (id is String && timestamp != null) {
        final owner = _owner!;
        _queue(
          () => _history.markRemote(
            owner,
            pending.session.id,
            messageIds: [pending.message.id, id],
          ),
          sessionId: pending.session.id,
        );
      }
    }
    _notify();
  }

  void _clearPending() {
    for (final pending in _pendingReplies.values) {
      pending.timer.cancel();
    }
    _pendingReplies.clear();
  }

  void _setDelivery(
    ChatMessage message,
    ChatSession session,
    MessageDelivery delivery, {
    String? reason,
  }) {
    if (session.id == activeSessionId) {
      _messages.updateDelivery(message.id, delivery, reason);
    }
    final owner = _owner!;
    _queue(
      () => _history.updateDelivery(owner, message.id, delivery),
      sessionId: session.id,
    );
  }

  void _fail(String requestId, String reason) {
    final pending = _pendingReplies.remove(requestId);
    if (pending == null) return;
    _markFailed(pending, reason);
    _notify();
  }

  void _markFailed(_PendingReply pending, String reason) {
    pending.timer.cancel();
    if (!_deleted.contains(pending.session.id)) {
      _setDelivery(
        pending.message,
        pending.session,
        MessageDelivery.failed,
        reason: reason,
      );
    }
  }

  void _failAll(String reason) {
    for (final pending in _pendingReplies.values) {
      _markFailed(pending, reason);
    }
    _pendingReplies.clear();
    _notify();
  }

  ChatSession _appendMessage(ChatMessage message, ChatSession origin) {
    final current =
        _sessions.where((s) => s.id == origin.id).firstOrNull ?? origin;
    final active = _activeSession == null || _activeSession!.id == origin.id;
    if (active && !_messages.add(message)) return current;
    final session = current.copyWith(
      title: message.isUser && current.title == 'Nouvelle conversation'
          ? _deriveTitle(message.content)
          : null,
      updatedAt: DateTime.now(),
      messageCount: current.messageCount + 1,
      messages: const [],
    );
    if (active) _activeSession = session;
    _sessions.removeWhere((s) => s.id == session.id);
    _sessions.insert(0, session);
    final owner = _owner!;
    _lastMessageWrite = _queue(
      () => _history.append(owner, session, message),
      sessionId: session.id,
    );
    return session;
  }

  String _deriveTitle(String content) {
    final clean = content.trim().replaceAll(RegExp(r'\s+'), ' ');
    return clean.length <= 42 ? clean : '${clean.substring(0, 42)}…';
  }
}

class _ConversationMessages {
  final _items = <ChatMessage>[];
  final _positions = <String, int>{};
  late final List<ChatMessage> view = UnmodifiableListView(_items);

  int? indexOf(String id) => _positions[id];

  bool add(ChatMessage message) {
    if (_positions.containsKey(message.id)) return false;
    _positions[message.id] = _items.length;
    _items.add(message);
    return true;
  }

  void clear() {
    _positions.clear();
    _items.clear();
  }

  void replace(List<ChatMessage> page) {
    clear();
    for (final message in page) {
      add(message);
    }
  }

  void prepend(List<ChatMessage> page) {
    final older = <ChatMessage>[];
    for (final message in page) {
      if (_positions.containsKey(message.id)) continue;
      _positions[message.id] = older.length;
      older.add(message);
    }
    if (older.isEmpty) return;
    _items.insertAll(0, older);
    _reindexFrom(older.length);
  }

  void remove(String id) {
    final index = _positions.remove(id);
    if (index == null) return;
    _items.removeAt(index);
    _reindexFrom(index);
  }

  void _reindexFrom(int start) {
    for (var i = start; i < _items.length; i++) {
      _positions[_items[i].id] = i;
    }
  }

  void updateDelivery(String id, MessageDelivery delivery, String? reason) {
    final index = _positions[id];
    if (index == null) return;
    _items[index] = _items[index].withDelivery(delivery, error: reason);
  }
}
