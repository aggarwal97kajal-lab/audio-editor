import 'package:flutter/material.dart';

class C {
  static const bg = Color(0xFF0E1014);
  static const surface = Color(0xFF171A21);
  static const surface2 = Color(0xFF1A1D24);
  static const border = Color(0xFF2A2F38);
  static const text = Color(0xFFEDEFF3);
  static const muted = Color(0xFF8A909C);
  static const accent = Color(0xFFFF5A5F);
  static const onAccent = Color(0xFF2A0607);
  static const amber = Color(0xFFFFC24D);
  static const teal = Color(0xFF3DD6C4);
  static const violet = Color(0xFFB48CFF);
  static const blue = Color(0xFF4DA3FF);
  static const trackColors = [teal, accent, violet, amber, blue, Color(0xFF7BE07B)];
}

ThemeData buildTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: C.bg,
    colorScheme: const ColorScheme.dark(
      primary: C.accent,
      onPrimary: C.onAccent,
      secondary: C.teal,
      surface: C.surface,
      onSurface: C.text,
      error: C.amber,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: C.bg,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: C.text),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: C.accent,
      inactiveTrackColor: C.border,
      thumbColor: Colors.white,
      overlayColor: Color(0x33FF5A5F),
      trackHeight: 5,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? C.onAccent : C.muted),
      trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? C.accent : C.border),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: C.surface2,
      contentTextStyle: TextStyle(color: C.text),
      behavior: SnackBarBehavior.floating,
    ),
  );
}
