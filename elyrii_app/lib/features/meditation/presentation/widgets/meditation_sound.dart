import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../controllers/meditation_controller.dart';

/// One local loop per session, created only after an explicit tap.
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
  AudioPlayer? _player;
  bool _enabled = false;
  bool _playing = false;
  Future<void> _pending = Future.value();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_sync);
  }

  @override
  void didUpdateWidget(MeditationSound oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller.removeListener(_sync);
      widget.controller.addListener(_sync);
      _enabled = false;
      _sync();
    }
  }

  void _sync() {
    final play = _enabled && widget.controller.isRunning;
    if (play == _playing) return;
    _playing = play;
    // Serialize taps with lifecycle changes and skip obsolete play requests.
    _pending = _pending.then((_) async {
      try {
        if (!play) {
          await _player?.pause();
        } else if (mounted && _playing) {
          if (_player == null) {
            final player = _player =
                widget.createPlayer?.call() ?? AudioPlayer();
            await player.setReleaseMode(ReleaseMode.loop);
            await player.setVolume(.45);
            await player.setSource(AssetSource('audio/rivage.mp3'));
          }
          if (mounted && _playing) await _player!.resume();
        }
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
    final player = _player;
    _player = null;
    try {
      await player?.dispose();
    } catch (_) {
      // The audio platform may already have shut down.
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
    final dark = Theme.of(context).brightness == Brightness.dark;
    return TextButton.icon(
      style: TextButton.styleFrom(
        foregroundColor: context.textPrimary,
        backgroundColor: (dark ? AppColors.cardDark : AppColors.cardLight)
            .withValues(alpha: .78),
        minimumSize: const Size(
          AppDimensions.spacing48,
          AppDimensions.spacing48,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimensions.spacing16,
        ),
        textStyle: AppTextStyles.buttonSmall(),
      ),
      icon: Icon(
        _enabled ? Icons.volume_up_outlined : Icons.volume_off_outlined,
        size: AppDimensions.iconSm,
      ),
      label: Text(
        _enabled ? 'Rivage · Couper le son' : 'Rivage · Activer le son',
      ),
      onPressed: () {
        setState(() => _enabled = !_enabled);
        _sync();
      },
    );
  }
}
