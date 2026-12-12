import 'dart:convert';

import 'package:elyrii_app/core/config/mascot_3d_config.dart';
import 'package:elyrii_app/core/config/mascot_themes.dart';
import 'package:elyrii_app/core/widgets/mascot_3d_viewer.dart';
import 'package:elyrii_app/core/widgets/mascot_look.dart';
import 'package:elyrii_app/core/widgets/mascot_poster.dart';
import 'package:elyrii_app/core/widgets/mascot_with_accessories.dart';
import 'package:elyrii_app/features/mascot/data/models/mascot_accessory.dart';
import 'package:elyrii_app/features/mascot/data/models/mascot_appearance.dart';
import 'package:elyrii_app/features/mascot/presentation/providers/mascot_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('switches fitted accessories in the same animated scene', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final provider = MascotProvider();
    await provider.loadMascot();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: const MaterialApp(
          home: MascotWithAccessories(
            config: Mascot3DConfig(),
            width: 200,
            height: 250,
          ),
        ),
      ),
    );
    final sceneState = tester.state(find.byType(Mascot3DViewer));
    Mascot3DViewer viewer() => tester.widget(find.byType(Mascot3DViewer));
    expect(viewer().accessoryVariant, isNull);
    expect(viewer().config.assetPath, 'assets/optimized/mascot_wardrobe.glb');

    provider.equipCosmetic('round_glasses', completedChallenges: 36);
    await tester.pump();
    expect(viewer().accessoryVariant, 'round_glasses');
    expect(tester.state(find.byType(Mascot3DViewer)), same(sceneState));

    provider.equipCosmetic('cozy_scarf', completedChallenges: 36);
    await tester.pump();
    expect(viewer().accessoryVariant, 'round_glasses+cozy_scarf');
    expect(viewer().config.assetPath, 'assets/optimized/mascot_wardrobe.glb');
    expect(tester.state(find.byType(Mascot3DViewer)), same(sceneState));

    provider.equipCosmetic('cozy_scarf', completedChallenges: 36);
    await tester.pump();
    expect(viewer().accessoryVariant, 'round_glasses');
    await tester.pumpWidget(const SizedBox());
    provider.dispose();
  });

  testWidgets('live: false renders cached static poster instead of 3D viewer', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final provider = MascotProvider(userId: 'poster-test-user');
    await tester.runAsync(provider.loadMascot);
    const config = Mascot3DConfig.chatbotFull();
    final model = provider.mascot;
    final appearance = MascotAppearance(
      colors: Map.unmodifiable({
        ...MascotThemes.colorsFor(model.themeId),
        ...model.appearance.colors,
      }),
      finish: model.appearance.finish,
    );
    final key = MascotPosterStore.key(
      scope: provider.storageScope,
      assetPath: 'assets/optimized/mascot_wardrobe.glb',
      look: MascotLook.framed(
        config.copyWith(assetPath: 'assets/optimized/mascot_wardrobe.glb'),
        appearance: appearance,
        accessoryVariant: MascotAccessories.variantFor(model.equippedCosmetics),
      ),
      aspect: 1.0,
    );
    final frame = MascotPosterFrame(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      ),
      const [
        [0.0],
      ],
    );
    await tester.runAsync(() => MascotPosterStore.save(key, frame));
    addTearDown(() => MascotPosterStore.purgeScope(provider.storageScope));

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: const MaterialApp(
          home: MascotWithAccessories(
            config: config,
            width: 184,
            height: 184,
            live: false,
          ),
        ),
      ),
    );
    expect(find.byType(Mascot3DViewer), findsNothing);
    final poster = tester.widget<MascotPoster>(find.byType(MascotPoster));
    expect(poster.frame, same(frame));
    await tester.pumpWidget(const SizedBox());
    provider.dispose();
  });
}
