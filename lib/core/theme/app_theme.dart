import 'package:flutter/material.dart';

class AppTheme {
  AppTheme._();

  static const _primaryColor = Color(0xFF7C4DFF); // Фиолетовый акцент
  static const _secondaryColor = Color(0xFF03DAC6);
  static const _bgDark = Color(0xFF0A0A0F);
  static const _surfaceDark = Color(0xFF12121A);
  static const _cardDark = Color(0xFF1E1E2E);

  static final ThemeData dark = ThemeData(
    useMaterial3: true,
    visualDensity: VisualDensity.compact,
    brightness: Brightness.dark,
    colorScheme: const ColorScheme.dark(
      primary: _primaryColor,
      secondary: _secondaryColor,
      surface: _surfaceDark,
      onPrimary: Colors.white,
      onSurface: Colors.white,
    ),
    scaffoldBackgroundColor: _bgDark,
    cardColor: _cardDark,
    appBarTheme: const AppBarTheme(
      backgroundColor: _bgDark,
      elevation: 0,
      toolbarHeight: 48,
      centerTitle: true,
      titleTextStyle: TextStyle(
        color: Colors.white,
        fontSize: 16,
        fontWeight: FontWeight.bold,
        letterSpacing: 0.3,
      ),
      iconTheme: IconThemeData(color: Colors.white, size: 20),
    ),
    listTileTheme: const ListTileThemeData(
      dense: true,
      visualDensity: VisualDensity.compact,
      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 0),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 52,
      backgroundColor: _surfaceDark,
      indicatorColor: _primaryColor.withOpacity(0.2),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600);
        }
        return const TextStyle(color: Colors.white38, fontSize: 11);
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return const IconThemeData(color: _primaryColor, size: 20);
        }
        return const IconThemeData(color: Colors.white54, size: 20);
      }),
    ),
    textTheme: const TextTheme(
      headlineLarge: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
      headlineMedium: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600),
      titleLarge: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
      bodyLarge: TextStyle(color: Colors.white, fontSize: 13),
      bodyMedium: TextStyle(color: Colors.white70, fontSize: 12),
      labelSmall: TextStyle(color: Colors.white38, fontSize: 10),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      filled: true,
      fillColor: _cardDark,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide.none,
      ),
      hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: _primaryColor,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        elevation: 0,
      ),
    ),
  );
}
