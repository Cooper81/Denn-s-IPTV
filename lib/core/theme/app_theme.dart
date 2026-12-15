import 'package:material_ui/material_ui.dart';

abstract final class AppColors {
  static const background = Color(0xFF05060D);
  static const surface = Color(0xFF131523);
  static const surfaceHigh = Color(0xFF20233A);
  static const outline = Color(0xFF34385A);

  /// Flächen, durch die der Hintergrund schimmert.
  static const glass = Color(0xB3181A2B);

  /// Die drei Markenfarben.
  static const cyan = Color(0xFF22D3EE);
  static const violet = Color(0xFF8B5CF6);
  static const pink = Color(0xFFEC4899);

  /// Hervorhebung für ausgewählte Chips und Schalter.
  static const mint = Color(0xFF4FE3C1);
  static const onMint = Color(0xFF05241E);

  static const accent = Color(0xFF6D5AE6);
  static const accentBright = cyan;
  static const text = Color(0xFFF5F6FD);
  static const textMuted = Color(0xFFA3A7CB);
  static const success = Color(0xFF45D08A);
  static const warning = Color(0xFFFFB84D);
  static const error = Color(0xFFFF6B70);
}

abstract final class AppGradients {
  static const brand = LinearGradient(
    colors: [AppColors.cyan, AppColors.violet, AppColors.pink],
  );

  /// Dunkler als [brand], damit weiße Schrift gut lesbar bleibt.
  static const button = LinearGradient(
    colors: [Color(0xFF0E9DB5), Color(0xFF7C4DEB), Color(0xFFD6337F)],
  );

  /// Füllung für Angewähltes und Ausgewähltes.
  static const selected = LinearGradient(
    colors: [Color(0xFF155E73), Color(0xFF3B3589)],
  );
  static const selectedFaint = LinearGradient(
    colors: [Color(0xCC155E73), Color(0x99312D6E), Color(0x22312D6E)],
  );

  /// Kaum sichtbare Kante ruhender Flächen.
  static const outline = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0x40FFFFFF), Color(0x1FFFFFFF)],
  );
  static const outlineBrand = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0x9922D3EE), Color(0x998B5CF6), Color(0x66EC4899)],
  );
}

abstract final class AppTheme {
  static const radius = BorderRadius.all(Radius.circular(18));

  static ThemeData get dark {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: AppColors.accent,
          brightness: Brightness.dark,
        ).copyWith(
          primary: AppColors.accent,
          onPrimary: Colors.white,
          secondary: AppColors.cyan,
          surface: AppColors.surface,
          onSurface: AppColors.text,
          onSurfaceVariant: AppColors.textMuted,
          outline: AppColors.outline,
          error: AppColors.error,
        );
    final base = ThemeData(
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.background,
      splashFactory: NoSplash.splashFactory,
    );

    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
      borderRadius: const BorderRadius.all(Radius.circular(12)),
      borderSide: BorderSide(color: color, width: width),
    );
    return base.copyWith(
      sliderTheme: const SliderThemeData(
        activeTrackColor: AppColors.violet,
        thumbColor: Colors.white,
        inactiveTrackColor: Color(0x40FFFFFF),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.cyan,
      ),
      textTheme: base.textTheme.apply(
        bodyColor: AppColors.text,
        displayColor: AppColors.text,
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: const Color(0x99101220),
        labelStyle: const TextStyle(color: AppColors.textMuted),
        hintStyle: const TextStyle(color: AppColors.textMuted),
        enabledBorder: border(AppColors.outline, 1),
        disabledBorder: border(AppColors.outline, 1),
        focusedBorder: border(AppColors.cyan, 2),
        prefixIconColor: AppColors.textMuted,
        errorBorder: border(AppColors.error, 1),
        focusedErrorBorder: border(AppColors.error, 2),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.surfaceHigh,
        contentTextStyle: TextStyle(color: AppColors.text),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: AppColors.outline),
        ),
      ),
    );
  }
}
