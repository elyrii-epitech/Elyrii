import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

const launchSceneDuration = Duration(milliseconds: 1300);

typedef LaunchFrame = ({Duration elapsed, double reveal});

class LaunchPainter extends CustomPainter {
  LaunchPainter({required this.frame, required this.image, required this.dark})
    : super(repaint: frame);

  final ValueListenable<LaunchFrame> frame;
  final ui.Image? image;
  final bool dark;
  static const _lavender = Color(0xFFB39AEF);
  static const _peach = Color(0xFFFFB799);
  static const _bearBounds = Rect.fromLTWH(-82.25, -92.75, 167, 167);
  static final _bearClip = Path()..addOval(_bearBounds);
  // The PNG also has stray pixels with alpha 1–2 inside the oval. Map
  // alpha 2..255 to 0..255 while preserving the antialiased edges.
  static const _cleanAlpha = ColorFilter.matrix([
    1, 0, 0, 0, 0, // Red
    0, 1, 0, 0, 0, // Green
    0, 0, 1, 0, 0, // Blue
    0, 0, 0, 255 / 253, -510 / 253, // Alpha
  ]);
  static const _water = LinearGradient(
    colors: [
      Color(0xFFA994F0),
      Color(0xFFCCBAFA),
      Color(0xFFF8BFBD),
      Color(0xFFB899F0),
    ],
  );
  static final _spark = Path()
    ..moveTo(0, -1)
    ..quadraticBezierTo(.1, -.13, .86, 0)
    ..quadraticBezierTo(.1, .13, 0, 1)
    ..quadraticBezierTo(-.1, .13, -.86, 0)
    ..quadraticBezierTo(-.1, -.13, 0, -1);

  @override
  void paint(Canvas canvas, Size size) {
    final (:elapsed, :reveal) = frame.value;
    final seconds = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    final centre = size.center(Offset.zero);
    final phase = elapsed.inMicroseconds / launchSceneDuration.inMicroseconds;
    final scene = Curves.easeInOut.transform(phase.clamp(0, 1));
    final lift = .5 - .5 * math.cos(phase * math.pi);
    final fade = 1 - Curves.easeInOut.transform((reveal * 2.2).clamp(0, 1));
    canvas.save();
    if (reveal > 0) _recede(canvas, size, reveal);
    canvas.drawColor(Colors.white, BlendMode.srcOver);
    canvas.translate(centre.dx, centre.dy);
    if (scene > 0) _landscape(canvas, size, scene, seconds, fade);
    _halo(
      canvas,
      Offset(0, -lift * 12),
      95 + scene * 46,
      const Color(0xFFB6A4FF),
      scene * (dark ? .48 : .62),
    );
    _lake(canvas, seconds, lift, fade, scene);
    if (image != null && fade > 0) {
      _lights(canvas, seconds, lift, fade * scene);
      _mascot(canvas, image!, seconds, lift, fade);
    }
    canvas.restore();
  }

  void _recede(Canvas canvas, Size size, double progress) {
    final t = Curves.easeInOutSine.transform(progress);
    final w = size.width;
    final h = size.height;
    final amplitude = math.min(w * .25, 115.0);
    final y = (h + 2 * amplitude) * t - amplitude;
    for (final (offset, opacity) in [(-.52, .22), (-.28, .4), (0.0, 1.0)]) {
      final edge = y + offset * amplitude;
      final path = Path()
        ..moveTo(0, edge)
        ..cubicTo(w * .35, edge - amplitude, w * .62, edge + amplitude, w, edge)
        ..lineTo(w, h + 2 * amplitude)
        ..lineTo(0, h + 2 * amplitude)
        ..close();
      if (opacity == 1) {
        canvas.clipPath(path);
      } else {
        canvas.drawPath(
          path,
          Paint()
            ..color = (dark ? const Color(0xFF7765C2) : const Color(0xFFE8DAFF))
                .withValues(alpha: opacity),
        );
      }
    }
  }

  void _landscape(
    Canvas canvas,
    Size size,
    double strength,
    double seconds,
    double fade,
  ) {
    final w = size.width;
    final bounds = Rect.fromCenter(
      center: Offset.zero,
      width: w,
      height: size.height,
    );
    final horizon = 46 + 38 * (1 - strength);
    final sky = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: dark
          ? const [
              Color(0xFF191731),
              Color(0xFF514580),
              Color(0xFF996F94),
              Color(0xFF433969),
              Color(0xFF1F1A39),
            ]
          : const [
              Color(0xFFECE6FF),
              Color(0xFFD8CCFF),
              Color(0xFFFFDBCC),
              Color(0xFFD5C7FB),
              Color(0xFFF5EFFF),
            ],
      stops: const [0, .35, .55, .63, 1],
    );
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = sky.createShader(bounds)
        ..color = Colors.white.withValues(alpha: strength),
    );
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 24
      ..color = Colors.white.withValues(alpha: strength * .09);
    for (final radius in [102.0, 149.0]) {
      canvas.drawArc(
        Rect.fromCircle(
          center: Offset(0, horizon),
          radius: radius + 64 * strength,
        ),
        math.pi,
        math.pi,
        false,
        arc,
      );
    }
    final sunlight = strength * fade;
    final sun = Offset(w * .34, horizon - 22 * strength);
    final light = dark ? const Color(0xFFFFDFD2) : const Color(0xFFFFF3C9);
    _halo(canvas, sun, 94, light, sunlight * .64);
    canvas.drawCircle(
      sun,
      17,
      Paint()..color = light.withValues(alpha: sunlight * .85),
    );
    for (var layer = 0; layer < 3; layer++) {
      final drift = math.sin(seconds * .8 + layer * 1.8);
      final y = horizon - 19 + 10 * layer;
      final depth = 22 + 15 * drift;
      final ridge = Path()
        ..moveTo(-w / 2, y)
        ..cubicTo(-.2 * w, y - depth, -.05 * w, y + depth, .17 * w, y + 3)
        ..quadraticBezierTo(.38 * w, y - 6 - layer * 5, w / 2, y - 2)
        ..lineTo(w / 2, horizon + 6)
        ..lineTo(-w / 2, horizon + 6)
        ..close();
      canvas.drawPath(
        ridge,
        Paint()
          ..color = (dark ? const Color(0xFF2C2459) : const Color(0xFF9B86DB))
              .withValues(alpha: strength * (.18 + layer * .1)),
      );
    }
    final glint = Paint()
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 10; i++) {
      final wave = math.sin(i * 5 + seconds * 3);
      final point = Offset(sun.dx + 6 * wave, horizon + 9 + i * 4.0);
      final half = Offset((18 - i * 1.5) * (1 + wave * .42), 0);
      canvas.drawLine(
        point - half,
        point + half,
        glint..color = light.withValues(alpha: (.66 - i * .06) * sunlight),
      );
    }
  }

  void _lake(
    Canvas canvas,
    double time,
    double lift,
    double fade,
    double scene,
  ) {
    canvas.save();
    canvas.translate(0, 66.75);
    canvas.scale(1, .195);
    _halo(
      canvas,
      Offset.zero,
      56.5 - lift * 8,
      const Color(0xFF614498),
      fade * (.23 + .20 * scene - lift * .14),
    );
    canvas.restore();
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final spread = Curves.easeInOut.transform((time / .9).clamp(0, 1));
    for (var i = 0; i < 3; i++) {
      final age = (time * .56 + i / 3) % 1;
      final radius = 19.25 + (54 + spread * 72) * age;
      final oval = Rect.fromCenter(
        center: const Offset(0, 67.5),
        width: radius * 2,
        height: radius * (.3 + age * .18),
      );
      final alpha = math.sin(math.pi * age) * (1.19 - .8 * age) * fade * scene;
      canvas.drawOval(
        oval,
        ring
          ..shader = _water.createShader(oval)
          ..color = Colors.white.withValues(alpha: alpha),
      );
    }
  }

  void _lights(Canvas canvas, double time, double lift, double fade) {
    for (final (x, y, radius, color, delay) in const [
      (-36.25, -74.5, 8.75, _lavender, 0.0),
      (78.0, -30.25, 7.75, _peach, .28),
      (-86.0, 10.0, 6.0, Colors.white, .4),
      (32.0, -102.0, 4.5, Colors.white, .61),
    ]) {
      final pulse = math.sin((time - delay) * 5) * (time * 4).clamp(0.0, 1.0);
      final opacity = color == Colors.white
          ? (time * 2 - delay).clamp(0.0, 1.0)
          : 1.0;
      final at = Offset(x * (1 + lift * .18), y - lift * 29 - 5 * pulse);
      _star(
        canvas,
        at,
        radius * (1 + pulse * .32),
        color.withValues(alpha: opacity * fade),
      );
    }
    canvas.drawCircle(
      Offset(-23.5, -81.25 - lift * 37),
      2,
      Paint()..color = _peach.withValues(alpha: fade),
    );
  }

  void _mascot(
    Canvas canvas,
    ui.Image bear,
    double time,
    double lift,
    double fade,
  ) {
    canvas.save();
    canvas.translate(0, -16 * lift - (1 - fade) * 12);
    canvas.rotate(-.048 * lift);
    canvas.scale(1 + .095 * lift);
    // The artwork fits inside this oval. Exclude faint pixels in the PNG's
    // corners as the white launch background gives way to the landscape.
    canvas.save();
    canvas.clipPath(_bearClip);
    canvas.drawImageRect(
      bear,
      Rect.fromLTWH(0, 0, bear.width.toDouble(), bear.height.toDouble()),
      _bearBounds,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = _cleanAlpha
        ..color = Colors.white.withValues(alpha: fade),
    );
    canvas.restore();
    final t = ((time % 2.6 - .12) / .86).clamp(0.0, 1.0);
    if (t > 0 && t < 1) {
      final glint = Offset(-46 + 105 * t, 41 - 71 * (t - .3) * (t - .3));
      final pulse = math.sin(t * math.pi) * fade;
      _halo(canvas, glint, 19, Colors.white, pulse * .86);
      _star(canvas, glint, 8 * pulse, Colors.white.withValues(alpha: pulse));
    }
    canvas.restore();
  }

  void _halo(
    Canvas canvas,
    Offset at,
    double radius,
    Color color,
    double opacity,
  ) {
    canvas.drawCircle(
      at,
      radius,
      Paint()
        ..shader = ui.Gradient.radial(at, radius, [
          color.withValues(alpha: opacity),
          color.withValues(alpha: 0),
        ]),
    );
  }

  void _star(Canvas canvas, Offset at, double radius, Color color) {
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.scale(radius);
    canvas.drawPath(_spark, Paint()..color = color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(LaunchPainter oldDelegate) =>
      dark != oldDelegate.dark ||
      image != oldDelegate.image ||
      frame != oldDelegate.frame;
}
