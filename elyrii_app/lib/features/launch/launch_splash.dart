import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'launch_painter.dart';

/// Overlays the real first route so it can lay out before the water recedes.
class LaunchSplash extends StatefulWidget {
  const LaunchSplash({
    super.key,
    required this.ready,
    required this.onArtworkReady,
    required this.onDismissed,
  });

  final bool ready;
  final VoidCallback onArtworkReady;
  final VoidCallback onDismissed;

  @override
  State<LaunchSplash> createState() => _LaunchSplashState();
}

class _LaunchSplashState extends State<LaunchSplash>
    with SingleTickerProviderStateMixin {
  static const _waveDuration = Duration(milliseconds: 850);
  static const _bear = AssetImage('assets/brand/launcher_bear.png');
  final _frame = ValueNotifier<LaunchFrame>((
    elapsed: Duration.zero,
    reveal: 0,
  ));
  late final Ticker _ticker;
  late final ImageStream _stream;
  late final ImageStreamListener _listener;
  ImageInfo? _image;
  bool _static = false;
  bool _decoded = false;
  bool _dismissed = false;
  Duration _revealStart = launchSceneDuration;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    _stream = _bear.resolve(ImageConfiguration.empty);
    _listener = ImageStreamListener(
      (image, _) => _loaded(image),
      onError: (_, _) => _loaded(null),
    );
    _stream.addListener(_listener);
  }

  void _loaded(ImageInfo? image) {
    _image?.dispose();
    _image = image;
    _decoded = true;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onArtworkReady();
      _syncMotion();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _static =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    _syncMotion();
  }

  @override
  void didUpdateWidget(LaunchSplash oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.ready != oldWidget.ready) _syncMotion();
  }

  void _syncMotion() {
    if (!_decoded || _dismissed) return;
    if (_static || _image == null) {
      _ticker.stop();
      _revealStart = launchSceneDuration;
      _frame.value = (elapsed: Duration.zero, reveal: 0);
      if (widget.ready) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _dismiss();
        });
      }
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  void _tick(Duration elapsed) {
    // The animation never decides where to navigate. A slow restore simply
    // keeps the bear floating until the requested page is available.
    if (!widget.ready && elapsed > _revealStart) _revealStart = elapsed;
    final reveal = elapsed <= _revealStart
        ? 0.0
        : (elapsed - _revealStart).inMicroseconds /
              _waveDuration.inMicroseconds;
    if (reveal >= 1) {
      _dismiss();
      return;
    }
    _frame.value = (elapsed: elapsed, reveal: reveal);
  }

  void _dismiss() {
    if (_dismissed || !widget.ready) return;
    _dismissed = true;
    _ticker.stop();
    widget.onDismissed();
  }

  @override
  void dispose() {
    _stream.removeListener(_listener);
    _image?.dispose();
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    return BlockSemantics(
      child: Semantics(
        label: 'Ouverture d’Elyrii',
        textDirection: TextDirection.ltr,
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
          child: AbsorbPointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: LaunchPainter(
                  frame: _frame,
                  image: _image?.image,
                  dark: dark,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
