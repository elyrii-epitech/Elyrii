import 'package:flutter/material.dart';

import '../../localization/localization.dart';
import '../glass_bar_button.dart';

class ElyriiBackButton extends StatelessWidget {
  final VoidCallback? onPressed;
  const ElyriiBackButton({super.key, this.onPressed});

  @override
  Widget build(BuildContext context) => GlassBarButton(
    icon: Icons.chevron_left_rounded,
    tooltip: context.l10n.back,
    onPressed: onPressed ?? () => Navigator.of(context).maybePop(),
  );
}
