import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/diagnostics/app_diagnostics.dart';
import '../../domain/models/breath_phase.dart';

abstract class MeditationSoundPlayer {
  bool get enabled;
  Future<void> setEnabled(bool value);
  Future<void> playBell();
  Future<void> startAmbient({bool subtle = false});
  Future<void> playBreathPhase(BreathAction action, int durationSeconds);
  Future<void> pause();
  Future<void> resume();
  Future<void> stop();
  Future<void> dispose();
}

class AudioMeditationSoundPlayer implements MeditationSoundPlayer {
  static const _prefsKey = 'meditation_sound_enabled';
  static const _bellAsset = 'sounds/bell.wav';
  static const _ambientAsset = 'sounds/ambient_zen.wav';
  static const _inhaleChimeAsset = 'sounds/chime_inhale.wav';
  static const _exhaleChimeAsset = 'sounds/chime_exhale.wav';
  static const _subtleAmbientVolume = 0.28;
  static const _fullAmbientVolume = 0.55;
  static const _breathVolume = 0.65;

  @visibleForTesting
  static String breathAssetFor(BreathAction action, int seconds) {
    return action == BreathAction.expand
        ? _inhaleChimeAsset
        : _exhaleChimeAsset;
  }

  static final AudioContext _audioContext = AudioContext(
    android: const AudioContextAndroid(
      isSpeakerphoneOn: false,
      stayAwake: false,
      contentType: AndroidContentType.music,
      usageType: AndroidUsageType.media,
      audioFocus: AndroidAudioFocus.none,
    ),
    // AVAudioSessionCategory.ambient mixes with other apps automatically and
    // respects the silent switch; audioplayers asserts against explicitly
    // passing mixWithOthers alongside ambient.
    iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient),
  );

  VoidCallback? onChanged;
  bool _enabled = true;
  bool _hasUserOverride = false;
  bool _disposed = false;
  bool _ambientDesired = false;
  bool _ambientStarted = false;
  double _ambientVolume = _fullAmbientVolume;
  bool _breathStarted = false;
  bool _paused = false;
  BreathAction? _activeBreathAction;
  int _activeBreathDuration = 0;

  AudioPlayer? _bellPlayer;
  AudioPlayer? _ambientPlayer;
  AudioPlayer? _breathPlayer;
  bool _bellConfigured = false;
  bool _ambientConfigured = false;
  bool _breathConfigured = false;

  AudioMeditationSoundPlayer({this.onChanged}) {
    unawaited(_loadPreference());
  }

  @override
  bool get enabled => _enabled;

  bool get _hasActiveBreathWave =>
      _activeBreathAction == BreathAction.expand ||
      _activeBreathAction == BreathAction.contract;

  Future<void> _loadPreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getBool(_prefsKey);
      if (_disposed || _hasUserOverride || saved == null || saved == _enabled) {
        return;
      }
      _enabled = saved;
      if (!_enabled) {
        await _silenceActivePlayers();
      }
      onChanged?.call();
    } on MissingPluginException {
      // Headless tests run without platform channels.
    } catch (e) {
      AppDiagnostics.record('meditation_sound_failed', e);
    }
  }

  Future<void> _silenceActivePlayers() async {
    final ambient = _ambientPlayer;
    if (ambient != null && _ambientStarted) {
      try {
        await ambient.pause();
      } on MissingPluginException {
        // Ignore in headless tests.
      } catch (e) {
        AppDiagnostics.record('meditation_sound_failed', e);
      }
    }
    final breath = _breathPlayer;
    if (breath != null && _breathStarted) {
      try {
        await breath.pause();
      } on MissingPluginException {
        // Ignore in headless tests.
      } catch (e) {
        AppDiagnostics.record('meditation_sound_failed', e);
      }
    }
    final bell = _bellPlayer;
    if (bell != null) {
      try {
        await bell.stop();
      } on MissingPluginException {
        // Ignore in headless tests.
      } catch (e) {
        AppDiagnostics.record('meditation_sound_failed', e);
      }
    }
  }

  Future<void> _ensureAmbientPlaying() async {
    if (_disposed || !_enabled || !_ambientDesired || _paused) return;
    try {
      final player = _ambientPlayer ??= AudioPlayer();
      if (!_ambientConfigured) {
        _ambientConfigured = true;
        try {
          await player.setAudioContext(_audioContext);
        } on MissingPluginException {
          return;
        } catch (e) {
          AppDiagnostics.record('meditation_sound_failed', e);
        }
        await player.setReleaseMode(ReleaseMode.loop);
      }
      if (_disposed || !_enabled || !_ambientDesired || _paused) return;
      await player.setVolume(_ambientVolume);
      if (_ambientStarted) {
        await player.resume();
        return;
      }
      await player.stop();
      if (_disposed || !_enabled || !_ambientDesired || _paused) return;
      await player.play(AssetSource(_ambientAsset));
      if (_disposed) return;
      if (!_ambientDesired) {
        await player.stop();
        _ambientStarted = false;
      } else if (!_enabled || _paused) {
        await player.pause();
        _ambientStarted = true;
      } else {
        _ambientStarted = true;
      }
    } on MissingPluginException {
      // Headless tests run without platform channels.
    } catch (e) {
      AppDiagnostics.record('meditation_sound_failed', e);
    }
  }

  Future<void> _resumeBreathIfActive() async {
    if (_disposed || !_enabled || _paused) return;
    final breath = _breathPlayer;
    if (breath != null && _breathStarted && _hasActiveBreathWave) {
      try {
        await breath.resume();
      } on MissingPluginException {
        // Ignore in headless tests.
      } catch (e) {
        AppDiagnostics.record('meditation_sound_failed', e);
      }
    }
  }

  @override
  Future<void> setEnabled(bool value) async {
    if (_disposed) return;
    _hasUserOverride = true;
    _enabled = value;
    if (!value) {
      await _silenceActivePlayers();
    } else if (!_paused) {
      if (_ambientDesired) {
        await _ensureAmbientPlaying();
      }
      await _resumeBreathIfActive();
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefsKey, value);
    } on MissingPluginException {
      // Headless tests run without platform channels.
    } catch (e) {
      AppDiagnostics.record('meditation_sound_failed', e);
    }
  }

  @override
  Future<void> playBell() async {
    if (_disposed || !_enabled) return;
    try {
      final player = _bellPlayer ??= AudioPlayer();
      if (!_bellConfigured) {
        _bellConfigured = true;
        try {
          await player.setAudioContext(_audioContext);
        } on MissingPluginException {
          return;
        } catch (e) {
          AppDiagnostics.record('meditation_sound_failed', e);
        }
        await player.setReleaseMode(ReleaseMode.stop);
      }
      if (_disposed || !_enabled) return;
      await player.stop();
      if (_disposed || !_enabled) return;
      await player.play(AssetSource(_bellAsset));
    } on MissingPluginException {
      // Headless tests run without platform channels.
    } catch (e) {
      AppDiagnostics.record('meditation_sound_failed', e);
    }
  }

  @override
  Future<void> startAmbient({bool subtle = false}) async {
    if (_disposed) return;
    _ambientDesired = true;
    _ambientVolume = subtle ? _subtleAmbientVolume : _fullAmbientVolume;
    _paused = false;
    if (!_enabled) return;
    await _ensureAmbientPlaying();
  }

  @override
  Future<void> playBreathPhase(BreathAction action, int durationSeconds) async {
    if (_disposed) return;
    _activeBreathAction = action;
    _activeBreathDuration = durationSeconds;

    if (action == BreathAction.hold || durationSeconds <= 0) {
      _breathStarted = false;
      final breath = _breathPlayer;
      if (breath != null) {
        try {
          await breath.stop();
        } on MissingPluginException {
          // Ignore in headless tests.
        } catch (e) {
          AppDiagnostics.record('meditation_sound_failed', e);
        }
      }
      return;
    }

    if (!_enabled || _paused) return;

    final asset = breathAssetFor(action, durationSeconds);
    try {
      final player = _breathPlayer ??= AudioPlayer();
      if (!_breathConfigured) {
        _breathConfigured = true;
        try {
          await player.setAudioContext(_audioContext);
        } on MissingPluginException {
          return;
        } catch (e) {
          AppDiagnostics.record('meditation_sound_failed', e);
        }
        await player.setReleaseMode(ReleaseMode.stop);
        await player.setVolume(_breathVolume);
      }
      if (_disposed ||
          !_enabled ||
          _paused ||
          _activeBreathAction != action ||
          _activeBreathDuration != durationSeconds) {
        return;
      }
      await player.stop();
      if (_disposed ||
          !_enabled ||
          _paused ||
          _activeBreathAction != action ||
          _activeBreathDuration != durationSeconds) {
        return;
      }
      await player.play(AssetSource(asset));
      if (_disposed) return;
      if (_activeBreathAction != action ||
          _activeBreathDuration != durationSeconds) {
        if (!_hasActiveBreathWave) {
          await player.stop();
          _breathStarted = false;
        }
        return;
      }
      if (!_enabled || _paused) {
        await player.pause();
        _breathStarted = true;
      } else {
        _breathStarted = true;
      }
    } on MissingPluginException {
      // Headless tests run without platform channels.
    } catch (e) {
      AppDiagnostics.record('meditation_sound_failed', e);
    }
  }

  @override
  Future<void> pause() async {
    if (_disposed) return;
    _paused = true;
    final ambient = _ambientPlayer;
    if (ambient != null && _ambientStarted) {
      try {
        await ambient.pause();
      } on MissingPluginException {
        // Headless tests run without platform channels.
      } catch (e) {
        AppDiagnostics.record('meditation_sound_failed', e);
      }
    }
    final breath = _breathPlayer;
    if (breath != null && _breathStarted) {
      try {
        await breath.pause();
      } on MissingPluginException {
        // Headless tests run without platform channels.
      } catch (e) {
        AppDiagnostics.record('meditation_sound_failed', e);
      }
    }
  }

  @override
  Future<void> resume() async {
    if (_disposed) return;
    _paused = false;
    if (!_enabled) return;
    if (_ambientDesired) {
      await _ensureAmbientPlaying();
    }
    await _resumeBreathIfActive();
  }

  @override
  Future<void> stop() async {
    _ambientDesired = false;
    _ambientStarted = false;
    _breathStarted = false;
    _paused = false;
    _activeBreathAction = null;
    _activeBreathDuration = 0;
    final ambient = _ambientPlayer;
    if (ambient != null) {
      try {
        await ambient.stop();
      } on MissingPluginException {
        // Headless tests run without platform channels.
      } catch (e) {
        AppDiagnostics.record('meditation_sound_failed', e);
      }
    }
    final breath = _breathPlayer;
    if (breath != null) {
      try {
        await breath.stop();
      } on MissingPluginException {
        // Headless tests run without platform channels.
      } catch (e) {
        AppDiagnostics.record('meditation_sound_failed', e);
      }
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    onChanged = null;
    _ambientDesired = false;
    _ambientStarted = false;
    _breathStarted = false;
    _paused = false;
    _activeBreathAction = null;
    _activeBreathDuration = 0;
    _bellConfigured = false;
    _ambientConfigured = false;
    _breathConfigured = false;
    final players = <AudioPlayer>[
      ?_bellPlayer,
      ?_ambientPlayer,
      ?_breathPlayer,
    ];
    _bellPlayer = null;
    _ambientPlayer = null;
    _breathPlayer = null;
    for (final player in players) {
      try {
        await player.dispose();
      } on MissingPluginException {
        // Ignore in headless tests.
      } catch (e) {
        AppDiagnostics.record('meditation_sound_failed', e);
      }
    }
  }
}
