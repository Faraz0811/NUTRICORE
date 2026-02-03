import 'package:flutter/material.dart';

class LandingTheme {
  // Background / surfaces
  static const Color bg = Color(0xFFFFFDFB);
  static const Color surface = Color(0xFFFFFFFF);

  // Text
  static const Color text = Color(0xFF2E2A28);
  static const Color muted = Color(0xFF6F6A64);

  // Brand
  static const Color brand = Color(0xFF5BBE93);
  static const Color brandSoft = Color(0xFFE6F4EC);

  // Borders / dividers
  static const Color outline = Color(0xFFEDE6DD);
  // Shadows
  static const List<BoxShadow> cardShadow = [
    BoxShadow(color: Color(0x14000000), blurRadius: 28, offset: Offset(0, 14)),
  ];
}
