import 'package:flutter/material.dart';

/// Colours from the web game.
abstract final class GhColors {
  static const ink = Color(0xFF14160F);
  static const panel = Color(0xFF1B1E18);
  static const paper = Color(0xFFF1EFE6);
  static const muted = Color(0xFF9FA294);
  static const green = Color(0xFF5FD39A);
  static const amber = Color(0xFFF0A050);
  static const red = Color(0xFFFF7A6B);
  static const blue = Color(0xFF8FD3FF);
}

ThemeData grayhavenTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: GhColors.green,
    brightness: Brightness.dark,
    surface: GhColors.ink,
    primary: GhColors.green,
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: GhColors.ink,
    useMaterial3: true,
  );
}
