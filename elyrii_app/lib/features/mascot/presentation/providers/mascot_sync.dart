part of 'mascot_provider.dart';

extension _MascotSync on MascotProvider {
  Future<void> _persistAndSync() async {
    final session = _sessionRevision;
    if (await _saveMascot(markForSync: true) && session == _sessionRevision) {
      await _syncToBackend();
    }
  }

  Future<void> _loadMascot(int session) async {
    _error = null;
    _notify();

    await _loadSavedMascot(session);
    if (_disposed || session != _sessionRevision) return;

    if (!_canSync) {
      _notify();
      return;
    }

    if (_pendingSync) {
      _notify();
      unawaited(_syncToBackend());
      return;
    }

    try {
      final localRevision = _syncRevision;
      final remote = await _repository.getRemote(_mascot);
      if (session != _sessionRevision ||
          _pendingSync ||
          localRevision != _syncRevision) {
        return;
      }
      _mascot = remote;
      await _saveMascot();
    } catch (e) {
      if (session == _sessionRevision) {
        _error = 'Ton apparence est conservée sur cet appareil. Réessaie de l’envoyer à ton compte.';
      }
    } finally {
      if (session == _sessionRevision) {
        _notify();
      }
    }
  }

  Future<void> _loadSavedMascot(int session) async {
    try {
      final saved = await _repository.readLocal(
        storageScope,
        needsSync: _needsSync,
        isCurrent: () => !_disposed && session == _sessionRevision,
      );
      if (_disposed || session != _sessionRevision || saved.model == null) {
        return;
      }
      _mascot = saved.model!;
      _pendingSync = saved.pending;
      _notify();
    } catch (_) {
      if (!_disposed && session == _sessionRevision) {
        _error = 'Impossible de charger ton apparence sur cet appareil.';
        _notify();
      }
    }
  }

  Future<bool> _saveMascot({bool markForSync = false}) {
    final snapshot = _mascot;
    final scope = storageScope;
    final session = _sessionRevision;
    final pending = markForSync && _needsSync;
    if (pending) _pendingSync = true;
    final save = _persistTail.then((_) async {
      try {
        await _repository.writeLocal(scope, snapshot, pending: pending);
        return true;
      } catch (e) {
        if (session == _sessionRevision) {
          _error = 'La personnalisation n’a pas pu être enregistrée. Réessaie.';
          _notify();
        }
        return false;
      }
    });
    _persistTail = save.then((_) {});
    return save;
  }

  Future<void> _syncToBackend() async {
    final session = _sessionRevision;
    while (_customizationFinalization != null) {
      await _customizationFinalization;
    }
    if (_disposed || session != _sessionRevision || !_canSync) return;
    final snapshot = _mascot;
    final scope = storageScope;
    final revision = ++_syncRevision;
    _isSyncing = true;
    _error = null;
    _notify();
    _syncTail = _syncTail.then((_) async {
      if (session != _sessionRevision) return;
      try {
        await _repository.saveRemote(snapshot);
        if (session == _sessionRevision && revision == _syncRevision) {
          _pendingSync = false;
          await _repository.markSynced(scope);
        }
      } catch (e) {
        if (session == _sessionRevision && revision == _syncRevision) {
          _error = 'Apparence enregistrée sur cet appareil. L’envoi à ton compte a échoué.';
        }
      } finally {
        if (session == _sessionRevision && revision == _syncRevision) {
          _isSyncing = false;
          _notify();
        }
      }
    });
    await _syncTail;
  }
}
