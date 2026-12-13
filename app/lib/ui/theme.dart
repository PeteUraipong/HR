import 'package:flutter/material.dart';

/// สีของร้าน (ตามต้นแบบ)
class Brand {
  static const bg = Color(0xFFF6F1E9);
  static const card = Color(0xFFFFFDF9);
  static const ink = Color(0xFF2B2520);
  static const muted = Color(0xFF7A6F64);
  static const line = Color(0xFFE4DACB);
  static const brand = Color(0xFF5B4636);
  static const accent = Color(0xFFB8893B);
  static const soft = Color(0xFFEFE7DA);
  static const off = Color(0xFF111111);
  static const ok = Color(0xFF2E9E5B);
  static const bad = Color(0xFFC0392B);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Brand.brand,
    primary: Brand.brand,
    surface: Brand.card,
    error: Brand.bad,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Brand.bg,
    appBarTheme: const AppBarTheme(backgroundColor: Brand.brand, foregroundColor: Colors.white),
    cardTheme: CardThemeData(
      color: Brand.card,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Brand.line),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      isDense: true,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(9), borderSide: const BorderSide(color: Brand.line)),
      enabledBorder:
          OutlineInputBorder(borderRadius: BorderRadius.circular(9), borderSide: const BorderSide(color: Brand.line)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9))),
    ),
  );
}
