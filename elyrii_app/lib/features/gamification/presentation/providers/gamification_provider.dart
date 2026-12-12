import 'package:flutter/foundation.dart';

import '../../../../core/config/dev_session.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/diagnostics/app_diagnostics.dart';
import '../../data/models/gamification_models.dart';
import '../../data/repositories/gamification_repository.dart';

class GamificationProvider extends ChangeNotifier {
  final GamificationRepository _repository;
  final bool Function()? _isDemoSession;
  final int Function()? _demoMoodCount;
  final int Function()? _demoJournalCount;
  String? _userId;
  bool _demo = false;
  bool _demoInitialized = false;
  int _sessionRevision = 0;
  int _loadRevision = 0;
  final Set<String> _rejectedProposalIds = {};
  final Map<String, ({int mood, int journal})> _demoBaselines = {};
  Future<void>? _loadFuture;
  DateTime? _loadedAt;
  final DateTime Function() _now;
  static const _freshFor = Duration(seconds: 30);
  final Set<String> _commands = {};
  bool _disposed = false;

  bool get _isDemo => _demo || _isDemoSession?.call() == true;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  List<ChallengeTemplate> _availableChallenges = const [];
  List<UserChallenge> _activeChallenges = const [];
  List<UserChallenge> _completedChallenges = const [];
  List<UserChallenge> _proposals = const [];
  bool _isLoading = false;
  String? _error;

  GamificationProvider({
    GamificationRepository? repository,
    ApiClient? client,
    this._isDemoSession,
    this._demoMoodCount,
    this._demoJournalCount,
    DateTime Function()? now,
  }) : assert(
         repository != null || client != null,
         'repository or client must be provided',
       ),
       _repository = repository ?? GamificationRepository(client: client!),
       _now = now ?? DateTime.now;

  void onUserChanged({String? userId, bool isDemo = false}) {
    if (_userId == userId && _demo == isDemo) return;
    resetSession();
    _userId = userId;
    _demo = isDemo;
  }

  void resetSession() {
    _sessionRevision++;
    _loadRevision++;
    _loadFuture = null;
    _loadedAt = null;
    _commands.clear();
    _rejectedProposalIds.clear();
    _demoBaselines.clear();
    _userId = null;
    _demo = false;
    _demoInitialized = false;
    _availableChallenges = const [];
    _activeChallenges = const [];
    _completedChallenges = const [];
    _proposals = const [];
    _isLoading = false;
    _error = null;
    _notify();
  }

  Map<String, Map<String, dynamic>> _evaluateDemoProgress(
    ChallengeTemplate template,
    DateTime now,
  ) {
    final result = <String, Map<String, dynamic>>{};
    final conditions = template.conditions;
    if (conditions is! List) return result;
    final updatedAt = now.toUtc().toIso8601String();
    final baseline = _demoBaselines[template.id] ?? (mood: 0, journal: 0);
    for (var i = 0; i < conditions.length; i++) {
      final raw = conditions[i];
      if (raw is! Map) continue;
      final type = raw['type'] as String?;
      final targetRaw = raw['target'];
      final target = targetRaw is int
          ? targetRaw
          : targetRaw is num
          ? targetRaw.toInt()
          : 1;
      final current = switch (type) {
        'mood_count' => ((_demoMoodCount?.call() ?? 0) - baseline.mood).clamp(
          0,
          1000000,
        ),
        'journal_count' =>
          ((_demoJournalCount?.call() ?? 0) - baseline.journal).clamp(
            0,
            1000000,
          ),
        _ => 0,
      };
      result['condition_$i'] = {
        'current': current,
        'target': target,
        'completed': current >= target,
        'updatedAt': updatedAt,
      };
    }
    return result;
  }

  @visibleForTesting
  void applyDevProgress() {
    final now = _now();
    _demoInitialized = true;
    _demoBaselines.clear();
    _availableChallenges = List.unmodifiable(
      DevSession.demoChallengeTemplates(now),
    );
    _activeChallenges = const [];
    _completedChallenges = const [];
    _proposals = const [];
    _isLoading = false;
    _loadedAt = now;
    _error = null;
    _notify();
  }

  List<ChallengeTemplate> get availableChallenges => _availableChallenges;
  List<UserChallenge> get activeChallenges => _activeChallenges;
  List<UserChallenge> get completedChallenges => _completedChallenges;
  List<UserChallenge> get proposals => _proposals;
  bool get isLoading => _isLoading;
  String? get error => _error;
  bool get hasLoadedData => _loadedAt != null;

  /// Loads all data in parallel.
  Future<void> loadAll({bool force = false}) {
    if (_loadFuture != null) return _loadFuture!;
    final loadedAt = _loadedAt;
    if (!force && loadedAt != null && _error == null) {
      final age = _now().difference(loadedAt);
      if (!age.isNegative && age < _freshFor) return Future.value();
    }
    late final Future<void> request;
    request = _loadAll().whenComplete(() {
      if (identical(_loadFuture, request)) _loadFuture = null;
    });
    return _loadFuture = request;
  }

  Future<void> _reloadAfterCommand() async {
    await _loadFuture;
    if (!_disposed) await loadAll(force: true);
  }

  /// Run after a confirmed mood/journal write, even inside the normal cache TTL.
  Future<void> refreshAfterActivity() async {
    final session = _sessionRevision;
    _loadedAt = null;
    await _loadFuture;
    if (_disposed || session != _sessionRevision) return;
    await loadAll(force: true);
  }

  Future<void> _loadAll() async {
    if (_isDemo) {
      if (!_demoInitialized) {
        applyDevProgress();
        return;
      }
      final now = _now();
      _activeChallenges = List.unmodifiable(
        _activeChallenges.map((challenge) {
          final template = challenge.template;
          if (template == null) return challenge;
          return UserChallenge(
            id: challenge.id,
            userId: challenge.userId,
            challengeId: challenge.challengeId,
            status: 'ACTIVE',
            progress: _evaluateDemoProgress(template, now),
            createdAt: challenge.createdAt,
            updatedAt: now,
            completedAt: challenge.completedAt,
            template: template,
          );
        }),
      );
      _isLoading = false;
      _error = null;
      _loadedAt = now;
      _notify();
      return;
    }
    final session = _sessionRevision;
    final request = ++_loadRevision;
    _isLoading = true;
    _error = null;
    _notify();
    try {
      final results = await Future.wait([
        _repository.getAvailableChallenges(),
        _repository.getActiveChallenges(),
        _repository.getCompletedChallenges(),
        _repository.getProposals(),
      ]);
      if (session != _sessionRevision || request != _loadRevision) return;
      _availableChallenges = List.unmodifiable(
        results[0] as List<ChallengeTemplate>,
      );
      _completedChallenges = List.unmodifiable(
        results[2] as List<UserChallenge>,
      );
      final completedIds = _completedChallenges
          .map((challenge) => challenge.id)
          .toSet();
      _activeChallenges = List.unmodifiable(
        (results[1] as List<UserChallenge>).where(
          (challenge) => !completedIds.contains(challenge.id),
        ),
      );
      _proposals = List.unmodifiable(
        (results[3] as List<UserChallenge>).where(
          (proposal) => !_rejectedProposalIds.contains(proposal.id),
        ),
      );
      _loadedAt = _now();
    } catch (e) {
      if (session == _sessionRevision && request == _loadRevision) {
        _error = e is ApiException
            ? e.message
            : 'Impossible de synchroniser tes défis. Réessaie.';
        AppDiagnostics.record('challenges_load_failed', e);
      }
    } finally {
      if (session == _sessionRevision && request == _loadRevision) {
        _isLoading = false;
        _notify();
      }
    }
  }

  /// Starts a SYSTEM challenge and moves it to the active list.
  Future<bool> startChallenge(String challengeId) async {
    if (_isDemo) {
      if (!_demoInitialized) applyDevProgress();
      final index = _availableChallenges.indexWhere(
        (template) => template.id == challengeId,
      );
      if (index == -1) return false;
      final template = _availableChallenges[index];
      final now = _now();
      _demoBaselines[template.id] = (
        mood: _demoMoodCount?.call() ?? 0,
        journal: _demoJournalCount?.call() ?? 0,
      );
      _availableChallenges = List.unmodifiable([
        for (var i = 0; i < _availableChallenges.length; i++)
          if (i != index) _availableChallenges[i],
      ]);
      final active = UserChallenge(
        id: 'demo-active-$challengeId',
        userId: DevSession.userId,
        challengeId: template.id,
        status: 'ACTIVE',
        progress: _evaluateDemoProgress(template, now),
        createdAt: now,
        updatedAt: now,
        template: template,
      );
      _activeChallenges = List.unmodifiable([..._activeChallenges, active]);
      _notify();
      return true;
    }
    if (!_commands.add(challengeId)) return false;
    final session = _sessionRevision;
    try {
      await _repository.startChallenge(challengeId);
      if (session != _sessionRevision) return false;
      await _reloadAfterCommand();
      return session == _sessionRevision && !_disposed;
    } catch (e) {
      if (session != _sessionRevision) return false;
      _error = e is ApiException
          ? e.message
          : 'Impossible de synchroniser tes défis. Réessaie.';
      AppDiagnostics.record('challenge_start_failed', e);
      _notify();
      return false;
    } finally {
      if (session == _sessionRevision) _commands.remove(challengeId);
    }
  }

  /// Accepts an AI proposal and moves it to the active list.
  Future<bool> acceptChallenge(String challengeId) async {
    if (_isDemo) return true;
    if (!_commands.add(challengeId)) return false;
    final session = _sessionRevision;
    try {
      await _repository.acceptChallenge(challengeId);
      if (session != _sessionRevision) return false;
      await _reloadAfterCommand();
      return session == _sessionRevision && !_disposed;
    } catch (e) {
      if (session != _sessionRevision) return false;
      _error = e is ApiException
          ? e.message
          : 'Impossible de synchroniser tes défis. Réessaie.';
      _notify();
      return false;
    } finally {
      if (session == _sessionRevision) _commands.remove(challengeId);
    }
  }

  /// Manually completes an active challenge whose conditions are met.
  Future<bool> completeChallenge(String userChallengeId) async {
    if (_isDemo) {
      final index = _activeChallenges.indexWhere(
        (challenge) => challenge.id == userChallengeId,
      );
      if (index == -1) return false;
      final challenge = _activeChallenges[index];
      if (!challenge.isReadyToComplete) return false;
      final now = _now();
      _demoBaselines.remove(challenge.challengeId);
      _activeChallenges = List.unmodifiable([
        for (var i = 0; i < _activeChallenges.length; i++)
          if (i != index) _activeChallenges[i],
      ]);
      final completed = UserChallenge(
        id: challenge.id,
        userId: challenge.userId,
        challengeId: challenge.challengeId,
        status: 'COMPLETED',
        progress: challenge.progress,
        createdAt: challenge.createdAt,
        updatedAt: now,
        completedAt: now,
        template: challenge.template,
      );
      _completedChallenges = List.unmodifiable([
        ..._completedChallenges,
        completed,
      ]);
      _notify();
      return true;
    }
    if (!_commands.add(userChallengeId)) return false;
    final session = _sessionRevision;
    try {
      await _repository.completeChallenge(userChallengeId);
      if (session != _sessionRevision) return false;
      await _reloadAfterCommand();
      return session == _sessionRevision && !_disposed;
    } catch (e) {
      if (session != _sessionRevision) return false;
      _error = e is ApiException
          ? e.message
          : 'Impossible de synchroniser tes défis. Réessaie.';
      AppDiagnostics.record('challenge_complete_failed', e);
      _notify();
      return false;
    } finally {
      if (session == _sessionRevision) _commands.remove(userChallengeId);
    }
  }

  /// Rejects an AI proposal.
  Future<bool> rejectChallenge(String challengeId) async {
    if (_isDemo) return true;
    if (!_commands.add(challengeId)) return false;
    final session = _sessionRevision;
    try {
      await _repository.rejectChallenge(challengeId);
      if (session != _sessionRevision) return false;
      _rejectedProposalIds.add(challengeId);
      _proposals = List.unmodifiable(
        _proposals.where((c) => c.id != challengeId),
      );
      _notify();
      return true;
    } catch (e) {
      if (session != _sessionRevision) return false;
      _error = e is ApiException
          ? e.message
          : 'Impossible de synchroniser tes défis. Réessaie.';
      _notify();
      return false;
    } finally {
      if (session == _sessionRevision) _commands.remove(challengeId);
    }
  }
}
