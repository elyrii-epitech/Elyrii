import 'package:elyrii_app/app/router/page_transitions.dart';
import 'package:elyrii_app/core/constants/avatar_options.dart';
import 'package:elyrii_app/core/theme/app_theme.dart';
import 'package:elyrii_app/core/widgets/section_sky_header.dart';
import 'package:elyrii_app/core/widgets/section_status.dart';
import 'package:elyrii_app/core/widgets/user_avatar.dart';
import 'package:flutter/cupertino.dart' show CupertinoPage;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets('the avatar picker presets resolve to distinct bundled images', (
    tester,
  ) async {
    final presets = kAvatarOptions.where((option) => !option.isMascot);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Wrap(
            children: [
              for (final option in presets) UserAvatar(pfp: option.url),
            ],
          ),
        ),
      ),
    );
    final assets = tester.widgetList<Image>(find.byType(Image)).map((image) {
      final resized = image.image as ResizeImage;
      return (resized.imageProvider as AssetImage).assetName;
    }).toSet();
    expect(assets, hasLength(presets.length));
    for (final option in presets) {
      expect(avatarIdFromPfp(option.url), option.id);
      expect(assets, contains(option.asset));
    }
    expect(avatarIdFromPfp('https://example.org/avatar.png'), '__custom__');
  });

  testWidgets(
    'high contrast disables glass blur and reduced motion avoids a spinning status',
    (tester) async {
      const message = 'Chargement des notes…';
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const MediaQuery(
            data: MediaQueryData(highContrast: true, disableAnimations: true),
            child: Scaffold(
              body: Column(
                children: [
                  SectionTitleBand(title: 'Journal'),
                  SectionStatus.loading(message),
                ],
              ),
            ),
          ),
        ),
      );
      expect(
        tester.widget<BackdropFilter>(find.byType(BackdropFilter)).enabled,
        isFalse,
      );
      expect(find.bySemanticsLabel(message), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final reduced in [true, false]) {
    testWidgets('right-hand routes honor reduced motion ($reduced)', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: const Scaffold(),
          ),
        ),
      );
      final page = ElyriiPageTransitions.slideFromRight<void>(
        context: tester.element(find.byType(Scaffold)),
        key: const ValueKey('test'),
        child: const Text('Profil'),
      );
      if (reduced) {
        final fade = page as CustomTransitionPage<void>;
        expect(
          fade.transitionsBuilder(
            tester.element(find.byType(Scaffold)),
            const AlwaysStoppedAnimation(.5),
            const AlwaysStoppedAnimation(0),
            fade.child,
          ),
          isA<FadeTransition>(),
        );
      } else {
        expect(page, isA<CupertinoPage<void>>());
      }
    });
  }
}
