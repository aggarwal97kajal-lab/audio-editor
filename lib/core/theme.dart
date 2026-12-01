import 'package:flutter/material.dart';

class C {
  static const bg = Color(0xFF060918);
  static const bgDeep = Color(0xFF050713);
  static const surface = Color(0xFF12173A);
  static const surface2 = Color(0xFF1A2050);
  static const border = Color(0xFF262C5A);
  static const line = Color(0xFF1F2652);
  static const text = Color(0xFFEEF1FA);
  static const muted = Color(0xFF8E95B8);
  static const accent = Color(0xFFFF4F6E);
  static const accent2 = Color(0xFFFF4A57);
  static const onAccent = Colors.white;
  static const green = Color(0xFF4BE38A);
  static const cyan = Color(0xFF2EE6F0);
  static const magenta = Color(0xFFF062F5);
  static const accentGrad = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFFF8A5B), Color(0xFFFF4A6E), Color(0xFFD94BB0)],
    stops: [0, 0.55, 1],
  );
  static const violet2 = Color(0xFF7B5CFF);
  static const orange = Color(0xFFFF9A4D);
  static const bgGrad = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF0A0F2C), Color(0xFF0E1438), Color(0xFF181C50)],
  );
  static const amber = Color(0xFFFFC24D);
  static const teal = Color(0xFF3EE8E0);
  static const violet = Color(0xFFB48CFF);
  static const blue = Color(0xFF4DA3FF);
  static const trackColors = [accent, teal, magenta, amber, blue, green];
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
      overlayColor: Color(0x33FF4F6E),
      trackHeight: 5,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.white : C.muted),
      trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? C.accent : C.border),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: Color(0xFF151A40), showDragHandle: false),
    dialogTheme: DialogThemeData(
      backgroundColor: const Color(0xFF151A40),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    dividerColor: C.line,
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: C.surface2,
      contentTextStyle: TextStyle(color: C.text),
      behavior: SnackBarBehavior.floating,
    ),
  );
}
