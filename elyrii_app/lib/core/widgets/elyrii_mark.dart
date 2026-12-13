import 'package:flutter/material.dart';

class ElyriiMark extends StatelessWidget {
  const ElyriiMark({super.key, required this.size});
  static const asset = 'assets/brand/mascot_nav.png';
  final double size;

  @override
  Widget build(BuildContext context) => ClipOval(
    child: Image.asset(
      asset,
      width: size,
      height: size,
      fit: BoxFit.cover,
      excludeFromSemantics: true,
    ),
  );
}
