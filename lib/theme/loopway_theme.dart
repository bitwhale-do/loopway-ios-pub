// ignore: deprecated_member_use // Flutter 3.50 建议迁往 material_ui，MVP 沿用 SDK 内置 Material
import 'package:flutter/material.dart';

/// 配色取自 `圈途_HiFi视觉稿.html` 头部 :root。
abstract final class LoopwayColors {
  static const Color page = Color(0xFF070b14);
  static const Color page2 = Color(0xFF0b1220);
  static const Color ink = Color(0xFFf4f8ff);
  static const Color muted = Color(0xFF8b9bb4);
  static const Color line = Color(0x1AFFFFFF); // rgba(255,255,255,.10)
  static const Color glass = Color(0xBD0F1726); // rgba(15,23,38,.74)
  static const Color glass2 = Color(0xD1162034); // rgba(22,32,52,.82)

  static const Color lime = Color(0xFFb8ff5c);
  static const Color cyan = Color(0xFF4de3d0);
  static const Color violet = Color(0xFF8b7cff);
  static const Color coral = Color(0xFFff7a66);
  static const Color amber = Color(0xFFffc76b);
  static const Color danger = Color(0xFFff6b7a);
}

abstract final class LoopwayTheme {
  static ThemeData get dark {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: LoopwayColors.page,
      colorScheme: ColorScheme.fromSeed(
        seedColor: LoopwayColors.lime,
        brightness: Brightness.dark,
        primary: LoopwayColors.lime,
        secondary: LoopwayColors.cyan,
        surface: LoopwayColors.page2,
        error: LoopwayColors.danger,
      ),
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(
        bodyColor: LoopwayColors.ink,
        displayColor: LoopwayColors.ink,
      ),
      iconTheme: const IconThemeData(color: LoopwayColors.ink),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: LoopwayColors.glass2,
        contentTextStyle: TextStyle(color: LoopwayColors.ink),
      ),
    );
  }
}
