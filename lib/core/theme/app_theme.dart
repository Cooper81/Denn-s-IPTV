import 'package:material_ui/material_ui.dart';

abstract final class AppColors {
  static const background = Color(0xFF0B0E18);
  static const backgroundTop = Color(0xFF141A2E);
  static const surface = Color(0xFF181E30);
  static const surfaceHigh = Color(0xFF232B42);
  static const outline = Color(0xFF2E3752);
  static const accent = Color(0xFF3F7CFF);
  static const accentBright = Color(0xFF25D3D6);
  static const text = Color(0xFFF2F5FC);
  static const textMuted = Color(0xFFA3AEC9);
  static const success = Color(0xFF45D08A);
  static const warning = Color(0xFFFFB84D);
  static const error = Color(0xFFFF6B70);
}

abstract final class AppTheme {
  static const radius = BorderRadius.all(Radius.circular(16));

  static ThemeData get dark {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: AppColors.accent,
          brightness: Brightness.dark,
        ).copyWith(
          primary: AppColors.accent,
          onPrimary: Colors.white,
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
      textTheme: base.textTheme.apply(
        bodyColor: AppColors.text,
        displayColor: AppColors.text,
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: AppColors.surface,
        labelStyle: const TextStyle(color: AppColors.textMuted),
        hintStyle: const TextStyle(color: AppColors.textMuted),
        enabledBorder: border(AppColors.outline, 1),
        disabledBorder: border(AppColors.outline, 1),
        focusedBorder: border(Colors.white, 2),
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
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    );
  }
}
