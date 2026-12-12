import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../routes/app_routes.dart';
import '../data/repositories/meditation_repository.dart';
import '../domain/models/breath_phase.dart';
import 'controllers/meditation_controller.dart';

Future<void> launchBreathing(BuildContext context, Duration duration) =>
    launchSession(
      context,
      (controller) => controller
        ..setBreathingType(BreathingType.coherence)
        ..setSessionDuration(duration),
    );

/// Sessions launched outside the library own their controller. The summary
/// resets it before popping, so observe natural completion before that reset.
Future<void> launchSession(
  BuildContext context,
  void Function(MeditationController) configure, {
  VoidCallback? onCompleted,
}) async {
  final controller = MeditationController(
    repository: MeditationRepository(client: context.read<ApiClient>()),
  );
  try {
    configure(controller);
    if (onCompleted != null) {
      void observe() {
        if (!controller.isFinished || controller.remainingSeconds != 0) return;
        controller.removeListener(observe);
        onCompleted();
      }

      controller.addListener(observe);
    }
    unawaited(controller.startSession());
    await context.push(AppRoutes.meditationSession, extra: controller);
  } finally {
    controller.dispose();
  }
}
