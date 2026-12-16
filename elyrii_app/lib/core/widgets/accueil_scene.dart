import 'package:flutter/material.dart';

import '../../features/dashboard/data/accueil_activities.dart';
import 'atmosphere.dart';

class AccueilScene extends StatelessWidget {
  const AccueilScene({super.key, required this.decor, this.thumbnail = false});
  final MascotDecor decor;
  final bool thumbnail;

  @override
  Widget build(BuildContext context) => Atmosphere(switch (decor) {
    MascotDecor.arches => Landscape.meadow,
    MascotDecor.hills => Landscape.trail,
    MascotDecor.waves => Landscape.cove,
    MascotDecor.clearing => Landscape.garden,
  }, thumbnail: thumbnail);
}
