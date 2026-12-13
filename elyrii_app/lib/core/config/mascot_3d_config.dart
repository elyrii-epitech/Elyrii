import 'mascot_animations.dart';

class Mascot3DConfig {
  final String assetPath;
  final MascotAnimation initialAnimation;
  final double cameraOrbitTheta;
  final double cameraOrbitPhi;
  final double cameraOrbitRadius;
  final bool autoRotate;
  final double autoRotateSpeed;
  final bool interactionEnabled;
  final bool useCameraOrbit;
  final double? cameraTargetY;
  static const MascotAnimation _defaultAnimation = MascotAnimations.idle;
  static const String _defaultAsset = 'assets/optimized/mascot.glb';
  const Mascot3DConfig({
    this.assetPath = _defaultAsset,
    this.initialAnimation = _defaultAnimation,
    this.cameraOrbitTheta = 0,
    this.cameraOrbitPhi = 75,
    this.cameraOrbitRadius = 5.0,
    this.autoRotate = false,
    this.autoRotateSpeed = 20,
    this.interactionEnabled = false,
    this.useCameraOrbit = false,
    this.cameraTargetY,
  });

  const Mascot3DConfig.authPage()
    : assetPath = _defaultAsset,
      initialAnimation = _defaultAnimation,
      cameraOrbitTheta = 0,
      cameraOrbitPhi = 60,
      cameraOrbitRadius = 14.0,
      autoRotate = false,
      autoRotateSpeed = 15,
      interactionEnabled = false,
      useCameraOrbit = false,
      cameraTargetY = 0.35;

  const Mascot3DConfig.chatbotFull()
    : assetPath = _defaultAsset,
      initialAnimation = _defaultAnimation,
      cameraOrbitTheta = 0,
      cameraOrbitPhi = 75,
      cameraOrbitRadius = 5.0,
      autoRotate = false,
      autoRotateSpeed = 20,
      interactionEnabled = false,
      useCameraOrbit = false,
      cameraTargetY = null;

  const Mascot3DConfig.chatbotMinimized()
    : assetPath = _defaultAsset,
      initialAnimation = _defaultAnimation,
      cameraOrbitTheta = 0,
      cameraOrbitPhi = 75,
      cameraOrbitRadius = 5.0,
      autoRotate = false,
      autoRotateSpeed = 10,
      interactionEnabled = false,
      useCameraOrbit = false,
      cameraTargetY = null;

  Mascot3DConfig copyWith({
    String? assetPath,
    MascotAnimation? initialAnimation,
    double? cameraOrbitTheta,
    double? cameraOrbitPhi,
    double? cameraOrbitRadius,
    bool? autoRotate,
    double? autoRotateSpeed,
    bool? interactionEnabled,
    bool? useCameraOrbit,
    double? cameraTargetY,
  }) {
    return Mascot3DConfig(
      assetPath: assetPath ?? this.assetPath,
      initialAnimation: initialAnimation ?? this.initialAnimation,
      cameraOrbitTheta: cameraOrbitTheta ?? this.cameraOrbitTheta,
      cameraOrbitPhi: cameraOrbitPhi ?? this.cameraOrbitPhi,
      cameraOrbitRadius: cameraOrbitRadius ?? this.cameraOrbitRadius,
      autoRotate: autoRotate ?? this.autoRotate,
      autoRotateSpeed: autoRotateSpeed ?? this.autoRotateSpeed,
      interactionEnabled: interactionEnabled ?? this.interactionEnabled,
      useCameraOrbit: useCameraOrbit ?? this.useCameraOrbit,
      cameraTargetY: cameraTargetY ?? this.cameraTargetY,
    );
  }
}
