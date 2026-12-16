import 'package:flutter/foundation.dart';

import '../../features/mascot/data/models/mascot_appearance.dart';
import '../config/mascot_3d_config.dart';

@immutable
final class MascotLook {
  const MascotLook({
    this.appearance = MascotAppearance.defaults,
    this.accessoryVariant,
    this.cameraOrbit,
    this.cameraTarget,
  });

  MascotLook.framed(
    Mascot3DConfig config, {
    this.appearance = MascotAppearance.defaults,
    this.accessoryVariant,
  }) : cameraOrbit = config.useCameraOrbit
           ? '${config.cameraOrbitTheta}deg ${config.cameraOrbitPhi}deg '
                 '${config.cameraOrbitRadius}%'
           : null,
       cameraTarget = switch (config.cameraTargetY) {
         final y? => '0m ${y}m 0m',
         null => null,
       };

  final MascotAppearance appearance;
  final String? accessoryVariant;
  final String? cameraOrbit;
  final String? cameraTarget;

  Map<String, Object?> toJson() => {
    'colors': {
      for (final part in MascotColorPart.values)
        part.name: ?appearance.colors[part.name],
    },
    'finish': appearance.finish.name,
    'variant': accessoryVariant,
    'orbit': cameraOrbit,
    'target': cameraTarget,
  };

  @override
  bool operator ==(Object other) =>
      other is MascotLook &&
      other.appearance == appearance &&
      other.accessoryVariant == accessoryVariant &&
      other.cameraOrbit == cameraOrbit &&
      other.cameraTarget == cameraTarget;

  @override
  int get hashCode =>
      Object.hash(appearance, accessoryVariant, cameraOrbit, cameraTarget);
}
