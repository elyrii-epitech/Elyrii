import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../core/diagnostics/app_diagnostics.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/network/api_exception.dart';
import '../../data/demo_challenges.dart';
import '../../data/models/gamification_models.dart';
import '../../data/repositories/gamification_repository.dart';

enum _ChallengeAction { start, accept, reject, complete }

class GamificationProvider extends ChangeNotifier {
  final GamificationRepository _repository;
  final bool Function()? _isDemoSession;
  final int Function()? _demoMoodCount;
  final int Function()? _demoJournalCount;
  DemoChallenges? _demoChallenges;
  int get sessionRevision => _sessionRevision;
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
  int? _previousCount;
  ({int before, int after})? _celebration;
  ({int before, int after})? get celebration => _celebration;
  void dismissCelebration() {
    _celebration = null;
    _notify();
  }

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
    _proposalRefresh?.cancel();
    _loadFuture = null;
    _loadedAt = null;
    _previousCount = null;
    _celebration = null;
    _commands.clear();
    _rejectedProposalIds.clear();
    _userId = null;
    _demo = false;
    _demoChallenges = null;
    _availableChallenges = const [];
    _activeChallenges = const [];
    _completedChallenges = const [];
    _proposals = const [];
    _isLoading = false;
    _error = null;
    _notify();
  }

  DemoChallenges get _local => _demoChallenges ??= DemoChallenges(
    now: _now,
    moods: _demoMoodCount,
    notes: _demoJournalCount,
  );

  void _updateCelebration(int count) {
    final previous = _previousCount;
    if (previous != null && count > previous) {
      _celebration = (before: _celebration?.before ?? previous, after: count);
    } else if (previous != null && count < previous) {
      _celebration = null;
    }
    _previousCount = count;
  }

  void _loadDemo() {
    _availableChallenges = _local.available;
    _activeChallenges = _local.active;
    _completedChallenges = _local.completed;
    _proposals = const [];
    _isLoading = false;
    _error = null;
    _updateCelebration(_completedChallenges.length);
    _loadedAt = _now();
    _notify();
  }

  @visibleForTesting
  void applyDevProgress() => _loadDemo();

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

  bool _isCurrent(int session) => !_disposed && session == _sessionRevision;

  Future<void> _refresh(int session) async {
    await _loadFuture;
    if (_isCurrent(session)) await loadAll(force: true);
  }

  Future<void> refreshAfterActivity() {
    _loadedAt = null;
    return _refresh(_sessionRevision);
  }

  void _reportFailure(String event, Object error) {
    _error = error is ApiException
        ? error.message
        : 'Impossible de synchroniser tes défis. Réessaie.';
    AppDiagnostics.record(event, error);
  }

  Future<void> _loadAll() async {
    if (_isDemo) {
      _loadDemo();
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
      if (!_isCurrent(session) || request != _loadRevision) return;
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
      _updateCelebration(completedIds.length);
      _loadedAt = _now();
    } catch (e) {
      if (_isCurrent(session) && request == _loadRevision) {
        _reportFailure('challenges_load_failed', e);
      }
    } finally {
      if (_isCurrent(session) && request == _loadRevision) {
        _isLoading = false;
        _notify();
      }
    }
  }

  Future<bool> startChallenge(String id) =>
      _runCommand(id, _ChallengeAction.start);

  Future<bool> acceptChallenge(String id) =>
      _runCommand(id, _ChallengeAction.accept);

  Future<bool> completeChallenge(String id) async {
    if (!_activeChallenges.any(
      (item) => item.id == id && item.isReadyToComplete,
    )) {
      return false;
    }
    final session = _sessionRevision;
    final saved = await _runCommand(id, _ChallengeAction.complete);
    if (!saved || !_isCurrent(session) || _error != null) return false;
    if (_completedChallenges.any((item) => item.id == id && item.isCompleted)) {
      return true;
    }
    _error = 'Ton jardin n’est pas encore à jour. Actualise-le pour vérifier ce défi.';
    _notify();
    return false;
  }

  Future<bool> rejectChallenge(String id) =>
      _runCommand(id, _ChallengeAction.reject);

  Future<bool> _runCommand(String id, _ChallengeAction action) async {
    if (_disposed) return false;
    if (_isDemo) {
      final changed = switch (action) {
        _ChallengeAction.start => _local.start(id),
        _ChallengeAction.complete => _local.complete(id),
        _ChallengeAction.accept || _ChallengeAction.reject => false,
      };
      if (changed) _loadDemo();
      return changed;
    }
    if (!_commands.add(id)) return false;
    final session = _sessionRevision;
    try {
      final execute = switch (action) {
        _ChallengeAction.start => _repository.startChallenge,
        _ChallengeAction.complete => _repository.completeChallenge,
        _ChallengeAction.accept => _repository.acceptChallenge,
        _ChallengeAction.reject => _repository.rejectChallenge,
      };
      await execute(id);
      if (!_isCurrent(session)) return false;
      if (action == _ChallengeAction.reject) {
        _rejectedProposalIds.add(id);
        _proposals = List.unmodifiable(
          _proposals.where((item) => item.id != id),
        );
        _notify();
      } else {
        await _refresh(session);
      }
      return _isCurrent(session);
    } catch (error) {
      if (!_isCurrent(session)) return false;
      _reportFailure('challenge_${action.name}_failed', error);
      _notify();
      return false;
    } finally {
      if (session == _sessionRevision) _commands.remove(id);
    }
  }
}
