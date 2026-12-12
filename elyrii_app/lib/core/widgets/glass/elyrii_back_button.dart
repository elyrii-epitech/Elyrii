import 'package:flutter/material.dart';

import '../glass_bar_button.dart';

/// Shared back control for pushed pages, including pages with unsaved changes.
class ElyriiBackButton extends StatelessWidget {
  final VoidCallback? onPressed;

  const ElyriiBackButton({super.key, this.onPressed});

  @override
  Widget build(BuildContext context) => GlassBarButton(
    icon: Icons.chevron_left_rounded,
    tooltip: 'Retour',
    onPressed: onPressed ?? () => Navigator.of(context).maybePop(),
  );
}
