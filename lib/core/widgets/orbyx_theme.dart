import 'package:flutter/material.dart';

abstract final class OrbyxPalette {
  static const cream = Color(0xFFFFF6EC);
  static const surface = Color(0xFFFFFDFA);
  static const peach = Color(0xFFFFDBC4);
  static const border = Color(0xFFEAC9B6);
  static const ink = Color(0xFF502714);
  static const muted = Color(0xFF754B37);
  static const accent = Color(0xFFA13D23);
  static const coral = Color(0xFFFF786C);
  static const amber = Color(0xFFFFAF58);
  static const shadow = Color(0x287D3A1D);

  static const backdrop = RadialGradient(
    center: Alignment(.65, -.32),
    radius: 1.15,
    colors: [peach, cream],
  );

  static ThemeData theme() {
    final scheme = ColorScheme.fromSeed(seedColor: accent).copyWith(
      primary: accent,
      onPrimary: surface,
      primaryContainer: peach,
      onPrimaryContainer: ink,
      secondary: accent,
      onSecondary: surface,
      secondaryContainer: peach,
      onSecondaryContainer: ink,
      surface: surface,
      onSurface: ink,
      onSurfaceVariant: muted,
      outline: muted,
      outlineVariant: border,
      shadow: shadow,
    );
    final base = ThemeData(useMaterial3: true, colorScheme: scheme);
    const fieldShape = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(20)),
      borderSide: BorderSide(color: border),
    );
    return base.copyWith(
      scaffoldBackgroundColor: cream,
      canvasColor: surface,
      textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink),
      iconTheme: const IconThemeData(color: accent),
      appBarTheme: const AppBarTheme(
        backgroundColor: cream,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: cream,
        hintStyle: TextStyle(color: muted),
        enabledBorder: fieldShape,
        border: fieldShape,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(20)),
          borderSide: BorderSide(color: accent, width: 2),
        ),
        contentPadding: EdgeInsets.symmetric(horizontal: 18, vertical: 15),
      ),
      dialogTheme: const DialogThemeData(backgroundColor: surface),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: surface,
        modalBackgroundColor: surface,
      ),
      chipTheme: const ChipThemeData(
        backgroundColor: surface,
        selectedColor: peach,
        labelStyle: TextStyle(color: ink, fontSize: 14),
        side: BorderSide(color: border),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 1,
        shadowColor: shadow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: surface,
        indicatorColor: peach,
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: surface,
        selectedItemColor: accent,
        unselectedItemColor: muted,
        type: BottomNavigationBarType.fixed,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          backgroundColor: Colors.transparent,
          foregroundColor: ink,
          disabledBackgroundColor: border,
          disabledForegroundColor: muted,
          backgroundBuilder: (context, states, child) => DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              gradient: states.contains(WidgetState.disabled)
                  ? null
                  : const LinearGradient(colors: [coral, amber]),
            ),
            child: child,
          ),
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}
