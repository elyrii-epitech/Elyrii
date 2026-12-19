import 'dart:async';

class JournalAutosave {
  JournalAutosave({required this.persistDraft, required this.save});

  final Future<void> Function() persistDraft;
  final Future<void> Function() save;
  Timer? _local;
  Timer? _remote;
  Future<void>? _pending;

  void changed({required bool closing}) {
    cancelDraft();
    _local = Timer(const Duration(milliseconds: 200), persistDraft);
    if (!closing) schedule();
  }

  void schedule({bool followUp = false}) {
    pause();
    _remote = Timer(
      followUp ? const Duration(milliseconds: 500) : const Duration(seconds: 2),
      saveNow,
    );
  }

  Future<void> saveNow() {
    pause();
    return _pending ??= save().whenComplete(() => _pending = null);
  }

  Future<void>? get pending => _pending;
  void pause() => _remote?.cancel();
  void cancelDraft() => _local?.cancel();

  void dispose() {
    pause();
    cancelDraft();
  }
}
