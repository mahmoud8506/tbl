import 'package:flutter/material.dart';

/// MedQ design tokens. Dark indigo sidebar, light canvas, white cards,
/// indigo primary - the look approved in the mock-ups.
class T {
  static const indigo = Color(0xFF4F46E5);
  static const indigoSoft = Color(0xFFEEF0FE);
  static const indigoDeep = Color(0xFF3730A3);
  static const sidebarTop = Color(0xFF1B1846);
  static const sidebarBottom = Color(0xFF13112F);
  static const sidebarItem = Color(0xFF2B2760);
  static const canvas = Color(0xFFF6F7FB);
  static const card = Colors.white;
  static const border = Color(0xFFE8EAF2);
  static const borderSoft = Color(0xFFF0F1F7);
  static const ink = Color(0xFF111827);
  static const inkSoft = Color(0xFF374151);
  static const muted = Color(0xFF6B7280);
  static const faint = Color(0xFF9CA3AF);
  static const green = Color(0xFF16A34A);
  static const greenSoft = Color(0xFFE9F7EE);
  static const amber = Color(0xFFF59E0B);
  static const amberSoft = Color(0xFFFEF4E6);
  static const red = Color(0xFFEF4444);
  static const redSoft = Color(0xFFFDECEC);
  static const teal = Color(0xFF0D9488);
  static const tealSoft = Color(0xFFE6F5F3);

  static const r = Radius.circular(14);
  static const cardRadius = BorderRadius.all(Radius.circular(16));

  static List<BoxShadow> get cardShadow => const [
        BoxShadow(color: Color(0x0A101828), blurRadius: 10, offset: Offset(0, 2)),
      ];
}

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: T.indigo,
      primary: T.indigo,
      surface: T.card,
    ),
    scaffoldBackgroundColor: T.canvas,
    fontFamily: 'Roboto',
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: T.ink, displayColor: T.ink).copyWith(
          headlineMedium: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: T.ink, letterSpacing: -0.4),
          headlineSmall: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: T.ink, letterSpacing: -0.3),
          titleMedium: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: T.ink),
          titleSmall: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: T.ink),
          bodyMedium: const TextStyle(fontSize: 13.5, color: T.inkSoft, height: 1.45),
          bodySmall: const TextStyle(fontSize: 12.5, color: T.muted, height: 1.4),
          labelSmall: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: T.muted, letterSpacing: 0.4),
        ),
    dividerTheme: const DividerThemeData(color: T.borderSoft, thickness: 1, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: const Color(0xFFF7F8FC),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      hintStyle: const TextStyle(color: T.faint, fontSize: 13),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: T.border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: T.border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: T.indigo, width: 1.4)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: T.indigo,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: T.inkSoft,
        backgroundColor: Colors.white,
        side: const BorderSide(color: T.border),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: T.indigo,
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      side: const BorderSide(color: Color(0xFFCBD0DE), width: 1.4),
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? T.indigo : Colors.white),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: T.indigoSoft,
      side: BorderSide.none,
      labelStyle: const TextStyle(color: T.indigo, fontSize: 12, fontWeight: FontWeight.w600),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: T.ink, borderRadius: BorderRadius.circular(6)),
      textStyle: const TextStyle(color: Colors.white, fontSize: 12),
      waitDuration: const Duration(milliseconds: 400),
    ),
  );
}
