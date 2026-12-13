import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/diagnostics/app_diagnostics.dart';
import '../../../../core/widgets/glass_bar_button.dart';
import '../../domain/models/breath_phase.dart';
import '../controllers/meditation_controller.dart';

class MeditationSound extends StatefulWidget {
  const MeditationSound({
    super.key,
    required this.controller,
    this.createPlayer,
  });

  final MeditationController controller;
  final AudioPlayer Function()? createPlayer;

  @override
  State<MeditationSound> createState() => _MeditationSoundState();
}

class _MeditationSoundState extends State<MeditationSound> {
  static final _context = AudioContext(
    android: const AudioContextAndroid(audioFocus: AndroidAudioFocus.none),
    iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient),
  );

  static const _preference = 'meditation_sound_enabled';
  bool _changedByUser = false;
  AudioPlayer? _ambient;
  AudioPlayer? _cue;
  BreathAction? _phase;
  bool _finished = false;
  bool _enabled = false;
  bool _playing = false;
  Future<void> _pending = Future.value();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_sync);
    unawaited(_restorePreference());
  }

  Future<void> _restorePreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || _changedByUser || widget.controller.isFinished) return;
      if (prefs.getBool(_preference) == true) {
        setState(() => _enabled = true);
        _sync();
      }
    } catch (error) {
      AppDiagnostics.record('meditation_sound_preference_read_failed', error);
    }
  }

  Future<void> _toggle() async {
    _changedByUser = true;
    final value = !_enabled;
    setState(() => _enabled = value);
    _sync();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_enabled == value && !await prefs.setBool(_preference, value)) {
        throw StateError('Preference write refused');
      }
    } catch (error) {
      AppDiagnostics.record('meditation_sound_preference_write_failed', error);
    }
  }

  @override
  void didUpdateWidget(MeditationSound oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller.removeListener(_sync);
      widget.controller.addListener(_sync);
      _pending = _pending.then((_) => _release());
      _phase = null;
      _finished = false;
      _playing = false;
      _sync();
    }
  }

  AudioPlayer _createPlayer() => widget.createPlayer?.call() ?? AudioPlayer();

  String? _breathCue(BreathAction? phase) {
    final session = widget.controller;
    if (phase == null ||
        session.phaseSecondsRemaining != session.currentPhase.seconds) {
      return null;
    }
    return switch (phase) {
      BreathAction.expand => 'chime_inhale',
      BreathAction.contract => 'chime_exhale',
      BreathAction.hold => null,
    };
  }

  void _sync() {
    final session = widget.controller;
    final play = _enabled && session.isRunning;
    final finish = _enabled && session.isFinished;
    final phase = play && session.selectedBreathingType != null
        ? session.currentPhase.action
        : null;
    if (play == _playing && phase == _phase && finish == _finished) return;
    final start = play && !_playing;
    final signal = finish ? 'bell' : _breathCue(phase);
    _playing = play;
    _finished = finish;
    _phase = phase;
    _pending = _pending.then((_) async {
      if (!mounted) return;
      try {
        await _cue?.stop();
        if (!play) {
          await _ambient?.pause();
        } else if (start && _playing) {
          if (_ambient == null) {
            final player = _ambient = _createPlayer();
            await player.setAudioContext(_context);
            await player.setReleaseMode(ReleaseMode.loop);
            await player.setVolume(phase == null ? .55 : .28);
            await player.setSource(AssetSource('sounds/ambient_zen.wav'));
          }
          if (mounted && _playing) await _ambient!.resume();
        }
        if (signal == null ||
            !mounted ||
            !_enabled ||
            finish != _finished ||
            phase != _phase) {
          return;
        }
        final cue = _cue ??= _createPlayer();
        await cue.play(
          AssetSource('sounds/$signal.wav'),
          volume: .65,
          ctx: _context,
        );
      } catch (_) {
        _playing = false;
        await _release();
        if (!mounted) return;
        setState(() => _enabled = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Son indisponible. Ta séance continue en silence.'),
          ),
        );
      }
    });
  }

  Future<void> _release() async {
    final players = <AudioPlayer>[?_ambient, ?_cue];
    _ambient = null;
    _cue = null;
    for (final player in players) {
      try {
        await player.dispose();
      } catch (_) {
        continue;
      }
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_sync);
    _playing = false;
    unawaited(_pending.then((_) => _release()));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.controller.isFinished) return const SizedBox.shrink();
    return GlassBarButton(
      tooltip: _enabled ? 'Couper le son' : 'Activer le son',
      icon: _enabled ? Symbols.volume_up_rounded : Symbols.volume_off_rounded,
      onPressed: _toggle,
    );
  }
}
