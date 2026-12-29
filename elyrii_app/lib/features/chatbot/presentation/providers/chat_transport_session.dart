part of 'chatbot_provider.dart';

extension _ChatTransportSession on ChatbotProvider {
  Future<void> _ensureConnected() {
    if (isConnected || _disposed) return Future.value();
    if (_connecting != null) return _connecting!;
    late final Future<void> request;
    final revision = ++_connectionRevision;
    request = _connect(revision)
        .timeout(
          const Duration(seconds: 15),
          onTimeout: () {
            if (!_disposed && revision == _connectionRevision) {
              _connectionRevision++;
              _connectionError = 'La connexion au chat a expiré. Réessaie.';
            }
          },
        )
        .whenComplete(() {
          if (identical(_connecting, request)) _connecting = null;
        });
    return _connecting = request;
  }

  Future<void> _connect(int revision) async {
    if (isConnected || _disposed) return;
    final generation = _generation;
    _connectionError = null;
    try {
      await authorizeConnection?.call();
      final token = await _storage.getAccessToken();
      if (_disposed ||
          generation != _generation ||
          revision != _connectionRevision) {
        return;
      }
      final socket = await _connector(
        Uri.parse(ApiConfig.chatWsUrl()),
        token: token,
      );
      if (_disposed ||
          generation != _generation ||
          revision != _connectionRevision) {
        await socket.close();
        return;
      }
      _socket = socket;
      socket.frames.listen(
        (data) {
          if (_disposed || generation != _generation || _socket != socket) {
            return;
          }
          _receive(data);
        },
        cancelOnError: true,
        onError: (Object error) {
          if (_socket == socket) _connectionEnded();
        },
        onDone: () {
          if (_socket == socket) _connectionEnded();
        },
      );
    } catch (error) {
      if (!_disposed &&
          generation == _generation &&
          revision == _connectionRevision) {
        _connectionError = error is ChatTransportException
            ? error.message
            : 'Impossible de se connecter au chat. Tu peux réessayer.';
        _releaseSocket();
      }
    }
  }

  void _releaseSocket() {
    final socket = _socket;
    _socket = null;
    _connecting = null;
    _connectionRevision++;
    if (socket != null) unawaited(_closeSocket(socket));
  }

  Future<void> _closeSocket(ChatConnection socket) async {
    try {
      await socket.close();
    } catch (error) {
      AppDiagnostics.record('chat_close_failed', error);
    }
  }

  void _connectionEnded() {
    _releaseSocket();
    _failAll('Connexion interrompue. Tu peux réessayer.');
  }

  Future<void> _dispatch(
    ChatMessage message,
    ChatSession session,
    String requestId,
    int generation,
  ) async {
    final timer = Timer(_replyTimeout, () {
      if (!_disposed && generation == _generation) {
        _fail(
          requestId,
          'La réponse prend trop de temps. Tu peux réessayer ce message.',
        );
      }
    });
    // Overlapping replies share one uninterrupted typing announcement.
    if (!_isTypingIn(session.id)) {
      _typingTurns.update(session.id, (turn) => turn + 1, ifAbsent: () => 0);
    }
    _pendingReplies[requestId] = _PendingReply(message, session, timer);
    _notify();
    await _ensureConnected();
    if (_disposed ||
        generation != _generation ||
        !_pendingReplies.containsKey(requestId)) {
      return;
    }
    try {
      final socket = _socket;
      if (socket == null) {
        _fail(
          requestId,
          _connectionError ?? 'Impossible de se connecter au chat. Réessaie.',
        );
        return;
      }
      socket.send(
        jsonEncode({
          'message': message.content,
          'requestId': requestId,
          'messageId': message.id,
          'conversationId': session.id,
        }),
      );
    } catch (_) {
      _connectionEnded();
    }
  }
}
