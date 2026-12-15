import 'dart:async';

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
  String? _userId;
  bool _demo = false;
  int _sessionRevision = 0;
  int _loadRevision = 0;
  final Set<String> _rejectedProposalIds = {};
  Future<void>? _loadFuture;
  DateTime? _loadedAt;
  final DateTime Function() _now;
  static const _freshFor = Duration(seconds: 30);
  final Set<String> _commands = {};
  bool _disposed = false;
  Timer? _proposalRefresh;
  // A queued suggestion arrives asynchronously, after inference and delivery.
  // Cover the worker's 120 s generation timeout, e.g. a cold model load.
  static const _proposalRefreshDelays = [
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 15),
    Duration(seconds: 30),
    Duration(seconds: 30),
    Duration(seconds: 30),
    Duration(seconds: 30),
  ];

  bool get _isDemo => _demo || _isDemoSession?.call() == true;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _proposalRefresh?.cancel();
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
    _proposalRefresh?.cancel();
    _loadFuture = null;
    _loadedAt = null;
    _commands.clear();
    _rejectedProposalIds.clear();
    _userId = null;
    _demo = false;
    _availableChallenges = const [];
    _activeChallenges = const [];
    _completedChallenges = const [];
    _proposals = const [];
    _isLoading = false;
    _error = null;
    _notify();
  }

  @visibleForTesting
  void applyDevProgress() {
    final now = _now();
    _completedChallenges = List.unmodifiable(
      List.generate(DevSession.completedChallengeCount, (index) {
        final completedAt = DevSession.challengeCompletedAt(index, now);
        return UserChallenge(
          id: 'demo-completed-$index',
          userId: DevSession.userId,
          challengeId: 'demo-challenge-$index',
          status: 'COMPLETED',
          createdAt: completedAt,
          updatedAt: completedAt,
          completedAt: completedAt,
        );
      }),
    );
    _availableChallenges = const [];
    _activeChallenges = const [];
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

  Future<void> requestProposalIfDue() async {
    if (_disposed || _isDemo || _userId == null || !_commands.add('generate')) {
      return;
    }
    final session = _sessionRevision;
    try {
      final response = await _repository.requestProposal();
      if (response is Map &&
          response['status'] == 'queued' &&
          !_disposed &&
          session == _sessionRevision) {
        _refreshProposalsAfterQueue(session);
      }
    } catch (error) {
      AppDiagnostics.record('challenge_generation_failed', error);
    } finally {
      if (session == _sessionRevision) _commands.remove('generate');
    }
  }

  void _refreshProposalsAfterQueue(int session, [int attempt = 0]) {
    if (attempt >= _proposalRefreshDelays.length) return;
    _proposalRefresh?.cancel();
    _proposalRefresh = Timer(_proposalRefreshDelays[attempt], () async {
      if (_disposed || session != _sessionRevision || _proposals.isNotEmpty) {
        return;
      }
      await loadAll(force: true);
      if (!_disposed && session == _sessionRevision && _proposals.isEmpty) {
        _refreshProposalsAfterQueue(session, attempt + 1);
      }
    });
  }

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
      applyDevProgress();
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
      // The queued suggestion has arrived; accepting it later must not
      // restart the refresh chain.
      if (_proposals.isNotEmpty) _proposalRefresh?.cancel();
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
    if (_isDemo) return true;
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
