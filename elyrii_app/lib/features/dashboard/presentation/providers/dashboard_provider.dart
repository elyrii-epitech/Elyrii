import 'dart:async';
import 'dart:collection';

import 'package:flutter/material.dart';

import '../../../../core/config/dev_session.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/network/api_exception.dart';
import '../../data/accueil_activities.dart';
import '../../data/repositories/dashboard_repository.dart';
import '../../data/models/dashboard_models.dart';
import '../../domain/civil_day.dart';
import '../mood_presentation.dart';
export '../mood_presentation.dart';

class DashboardProvider extends ChangeNotifier {
  final DashboardRepository _repository;
  final VoidCallback? onMoodSaved;
  AccueilActivities? _activities;
  final bool Function()? _isDemoSession;
  int _sessionRevision = 0;
  bool _disposed = false;

  bool get _isDemo => _isDemoSession?.call() == true;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  bool _isLoading = false;
  bool _isSavingMood = false;
  DateTime? _cachedAt;
  final DateTime Function() _now;
  int _moodVersion = 0;
  bool _hasSavedMood = false;
  String? _error;

  MoodType? _selectedMood;

  int _currentStreak = 0;
  int _demoMoodCount = 0;

  final Map<CivilDay, ActivityTimelinePoint> _history = {};
  late final Map<CivilDay, ActivityTimelinePoint> _historyView =
      UnmodifiableMapView(_history);
  CalendarCoverage? _coverage;
  int _widestDays = 30;

  bool get isSavingMood => _isSavingMood;
  DateTime? get cachedAt => _cachedAt;
  bool get isLoading => _isLoading;
  String? get error => _error;
  MoodType? get selectedMood => _selectedMood;
  int get currentStreak => _currentStreak;
  int get demoMoodCount => _demoMoodCount;

  Map<CivilDay, ActivityTimelinePoint> get history => _historyView;

  CalendarCoverage? get coverage => _coverage;

  DashboardProvider({
    DashboardRepository? repository,
    ApiClient? apiClient,
    AccueilActivities? activities,
    this.onMoodSaved,
    this._isDemoSession,
    DateTime Function()? now,
  }) : assert(
         repository != null || apiClient != null,
         'repository or apiClient must be provided',
       ),
       _repository = repository ?? DashboardRepository(client: apiClient!),
       _now = now ?? DateTime.now {
    _activities = activities;
  }

  void resetSession() {
    _sessionRevision++;
    _loadInFlight = null;
    _loadInFlightDays = 0;
    _queuedDays = 0;
    _refreshQueued = false;
    _hasSavedMood = false;
    _selectedMood = null;
    _moodVersion++;
    _isSavingMood = false;
    _cachedAt = null;
    _currentStreak = 0;
    _demoMoodCount = 0;
    _history.clear();
    _coverage = null;
    _widestDays = 30;
    _isLoading = false;
    _error = null;
    _notify();
  }

  void onUserChanged({String? userId, bool isDemo = false}) {
    _repository.onUserChanged(userId: userId, isDemo: isDemo);
    resetSession();
  }

  void _applyDevStats(int days) {
    _applyStats(
      DashboardStats.fromJson(
        DevSession.statsPayload(
          now: _now(),
          moodLogsCount: _demoMoodCount,
          streak: _demoMoodCount > 0 ? 1 : 0,
          latestMood: _selectedMood?.name,
          rangeDays: days,
        ),
      ),
    );
    _error = null;
  }

  Future<bool> selectMood(MoodType mood) async {
    if (_selectedMood == mood || _isSavingMood || _disposed) return false;
    final session = _sessionRevision;
    _moodVersion++;
    final previous = _selectedMood;
    _selectedMood = mood;
    _error = null;
    _isSavingMood = !_isDemo;
    _notify();
    if (_isDemo) {
      _demoMoodCount++;
      _applyDevStats(_widestDays);
      _recordMoodLocally(mood);
      onMoodSaved?.call();
      return true;
    }
    try {
      await _repository.logMood(mood.name);
    } catch (error) {
      if (session != _sessionRevision || _disposed) return false;
      _selectedMood = previous;
      _isSavingMood = false;
      _error = error is ApiException
          ? error.message
          : 'Ton humeur n’a pas été enregistrée. Réessaie.';
      _notify();
      return false;
    }
    if (session != _sessionRevision || _disposed) return false;
    // A read started before the write finished cannot confirm the new mood.
    _moodVersion++;
    _hasSavedMood = true;
    _isSavingMood = false;
    _recordMoodLocally(mood);
    onMoodSaved?.call();
    _notify();
    if (session == _sessionRevision && !_disposed) {
      await _startLoad(_widestDays, refresh: true);
    }
    return true;
  }

  void _recordMoodLocally(MoodType mood) {
    final activities = _activities;
    if (activities == null) return;
    unawaited(
      activities.recordMood(day: CivilDay.fromLocal(_now()), mood: mood),
    );
  }

  Future<void>? _loadInFlight;
  int _loadInFlightDays = 0;
  int _queuedDays = 0;
  bool _refreshQueued = false;

  Future<void> loadDashboardData() => _startLoad(_widestDays);

  Future<void> ensureCalendarHistory(CivilMonth month) {
    final today = CivilDay.fromLocal(_now());
    final span = month.firstDay.isAfter(today)
        ? 30
        : month.firstDay.daysUntil(today) + 1;
    final days = span.clamp(30, 365);
    if (days > _widestDays) _widestDays = days;
    if (_coversDays(days)) return Future.value();
    return _startLoad(days);
  }

  bool _coversDays(int days) {
    final coverage = _coverage;
    if (coverage == null) return false;
    final today = CivilDay.fromLocal(_now());
    return !coverage.firstDay.isAfter(today.addDays(-(days - 1))) &&
        !coverage.throughDay.isBefore(today);
  }

  Future<void> _startLoad(int days, {bool refresh = false}) {
    if (_disposed) return Future.value();
    final inFlight = _loadInFlight;
    if (inFlight != null) {
      if (refresh) _refreshQueued = true;
      if (days > _loadInFlightDays && days > _queuedDays) _queuedDays = days;
      return inFlight;
    }
    late final Future<void> future;
    future = _runLoad(days, _sessionRevision).whenComplete(() {
      if (identical(_loadInFlight, future)) _loadInFlight = null;
    });
    _loadInFlight = future;
    return future;
  }

  Future<void> _runLoad(int days, int session) async {
    var rangeDays = days;
    while (true) {
      _loadInFlightDays = rangeDays;
      await _loadDashboardData(rangeDays);
      // A new account owns its own range and refresh queue.
      if (_disposed || session != _sessionRevision) return;
      _loadInFlightDays = 0;
      final queued = _queuedDays;
      final refresh = _refreshQueued;
      _queuedDays = 0;
      _refreshQueued = false;
      if (!refresh && (queued <= rangeDays || _coversDays(queued))) return;
      if (queued > rangeDays) rangeDays = queued;
    }
  }

  Future<void> _loadDashboardData(int days) async {
    if (_isDemo) {
      _applyDevStats(days);
      return;
    }
    final range = '${days}d';
    final session = _sessionRevision;
    final moodVersion = _moodVersion;
    _isLoading = true;
    _error = null;
    _notify();

    var networkFinished = false;
    unawaited(() async {
      try {
        final cached = await _repository.getCachedDashboard(range: range);
        if (_disposed ||
            session != _sessionRevision ||
            networkFinished ||
            cached == null) {
          return;
        }
        _applyDashboardData(cached, moodVersion);
      } catch (_) {}
    }());
    try {
      final data = await _repository.getDashboard(range: range);
      networkFinished = true;
      if (_disposed || session != _sessionRevision) return;
      _applyDashboardData(data, moodVersion);
    } catch (error) {
      networkFinished = true;
      if (_disposed || session != _sessionRevision) return;
      _error = error is ApiException
          ? error.message
          : 'Impossible de charger ton tableau de bord. Réessaie.';
      _isLoading = false;
      _notify();
    }
  }

  void _applyDashboardData(DashboardData data, int moodVersion) {
    final moodTypeStr = data.latestMood;
    _cachedAt = data.cachedAt;
    final canUpdateMood =
        moodVersion == _moodVersion &&
        !_isSavingMood &&
        (!_hasSavedMood || data.cachedAt == null);
    if (canUpdateMood && moodTypeStr != null) {
      _selectedMood = MoodType.values.firstWhere(
        (m) => m.name == moodTypeStr,
        orElse: () => MoodType.neutral,
      );
    } else if (canUpdateMood) {
      _selectedMood = null;
    }
    _applyStats(data.stats, fetchedAt: data.cachedAt);
  }

  void _applyStats(DashboardStats stats, {DateTime? fetchedAt}) {
    _currentStreak = stats.streak;
    _history
      ..clear()
      ..addEntries(
        stats.activityTimeline.map((point) => MapEntry(point.day, point)),
      );
    final through = CivilDay.fromLocal(fetchedAt ?? _now());
    _coverage = CalendarCoverage(
      firstDay: through.addDays(-(stats.rangeDays - 1)),
      throughDay: through,
    );
    _isLoading = false;
    _notify();
  }

  Future<void> refresh() async {
    await loadDashboardData();
  }
}
