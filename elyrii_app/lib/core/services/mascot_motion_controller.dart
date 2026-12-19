import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../config/mascot_animations.dart';

class MascotMotionController extends ChangeNotifier {
  MascotMotionController({Random? random}) : _random = random ?? Random();

  final Random _random;
  Timer? _timer;
  MascotAnimation _requested = MascotAnimations.idle;
  MascotAnimation _current = MascotAnimations.holdPose;
  int _trigger = 0;
  int _revision = 0;
  bool _enabled = false;
  bool _hasPlayed = false;
  int _lastAmbient = -1;

  MascotAnimation get current => _current;
  int get revision => _revision;

  void setAnimation(MascotAnimation animation, {int trigger = 0}) {
    if (_requested == animation && _trigger == trigger) return;
    _requested = animation;
    _trigger = trigger;
    if (_enabled) _beginRequest();
  }

  void setPlaybackEnabled(bool enabled) {
    if (!enabled) _hasPlayed = true;
    if (_enabled == enabled) return;
    _enabled = enabled;
    _timer?.cancel();
    if (!enabled) {
      _emit(MascotAnimations.holdPose);
    } else if (_hasPlayed && _requested.mode == MascotAnimationMode.once) {
      _rest();
    } else {
      _hasPlayed = true;
      _beginRequest();
    }
  }

  void _beginRequest() {
    _timer?.cancel();
    if (_requested == MascotAnimations.thinking) {
      _emit(MascotAnimations.attentive);
      _timer = Timer(const Duration(milliseconds: 400), () {
        _emit(MascotAnimations.thinking);
        _timer = Timer(MascotAnimations.thinking.duration * 2, () {
          _emit(MascotAnimations.idle);
        });
      });
    } else if (_requested == MascotAnimations.idle) {
      _rest();
    } else {
      _emit(_requested);
      if (_requested.mode == MascotAnimationMode.once) {
        _timer = Timer(_requested.duration, _rest);
      }
    }
  }

  void _rest() {
    _emit(MascotAnimations.idle);
    _timer = Timer(Duration(seconds: 10 + _random.nextInt(6)), () {
      const variations = [
        MascotAnimations.curious,
        MascotAnimations.cozy,
        MascotAnimations.stretch,
        MascotAnimations.acknowledge,
        MascotAnimations.nuzzle,
        MascotAnimations.delight,
      ];
      final next = _lastAmbient < 0
          ? _random.nextInt(variations.length)
          : (_lastAmbient + 1 + _random.nextInt(variations.length - 1)) %
                variations.length;
      _lastAmbient = next;
      final variation = variations[next];
      _emit(variation);
      _timer = Timer(variation.duration, _rest);
    });
  }

  void _emit(MascotAnimation animation) {
    _current = animation;
    _revision++;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
