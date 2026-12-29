import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

class AppColors {
  AppColors._();

  static const primary = Color(0xFF1559D6);
  static const secondary = Color(0xFF4285E8);
  static const success = Color(0xFF21875D);
  static const warning = Color(0xFFBA6300);
  static const danger = Color(0xFFD63A37);
  static const textPrimary = Color(0xFF101D38);
  static const textSecondary = Color(0xFF495B76);
  static const textTertiary = Color(0xFF657690);
  static const darkTextPrimary = Color(0xFFF4F7FF);
  static const darkTextSecondary = Color(0xFFBDCCE5);

  static const primaryGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF2974EE), Color(0xFF123EAB)],
  );
  static const darkCardGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF0C224D), Color(0xFF071127)],
  );
  static const heroGradient = LinearGradient(
    begin: Alignment.bottomLeft,
    end: Alignment.topRight,
    colors: [Color(0xFF103DA6), Color(0xFF1466EE)],
  );
}

extension FinanceColors on ColorScheme {
  Color get credit => brightness == Brightness.dark
      ? const Color(0xFF79DBB5)
      : const Color(0xFF006A49);
  Color get debit => brightness == Brightness.dark
      ? const Color(0xFFFFB4AD)
      : const Color(0xFFB32C2B);
}

class AppTheme {
  AppTheme._();

  static Future<Color> systemAccent() async {
    try {
      final argb = await const MethodChannel(
        'budget_boss/theme',
      ).invokeMethod<int>('accent');
      if (argb != null) {
        // Keep the wallpaper influence within the brand's blue range.
        final accent = HSLColor.fromColor(Color(argb));
        final blue = HSLColor.fromColor(AppColors.primary);
        return blue
            .withHue(accent.hue.clamp(208.0, 232.0))
            .withSaturation(.72 + .24 * accent.saturation)
            .toColor();
      }
    } on PlatformException {
      // The device may not expose a palette.
    } on MissingPluginException {
      // Non-Android hosts use the brand seed.
    }
    return AppColors.primary;
  }

  static ThemeData get lightTheme => build(Brightness.light);
  static ThemeData get darkTheme => build(Brightness.dark);

  static SystemUiOverlayStyle overlays(Brightness brightness) {
    final icons = brightness == Brightness.light
        ? Brightness.dark
        : Brightness.light;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: icons,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: icons,
      systemNavigationBarContrastEnforced: false,
    );
  }

  static ThemeData build(
    Brightness brightness, [
    Color seed = AppColors.primary,
  ]) {
    final colors = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
      surface: brightness == Brightness.light
          ? Colors.white
          : const Color(0xFF091327),
      surfaceContainerLow: brightness == Brightness.light
          ? const Color(0xFFF1F5FF)
          : const Color(0xFF111F39),
      surfaceContainer: brightness == Brightness.light
          ? const Color(0xFFEAF1FF)
          : const Color(0xFF172742),
      surfaceContainerHigh: brightness == Brightness.light
          ? const Color(0xFFE3EDFF)
          : const Color(0xFF213353),
    );
    // Outfit lacks the cedi sign. Keep amounts legible offline on all devices.
    final type = _buildTextTheme(
      brightness,
    ).apply(fontFamilyFallback: const ['Cedi']);
    final field = OutlineInputBorder(
      borderRadius: BorderRadius.circular(20),
      borderSide: BorderSide.none,
    );
    return ThemeData(
      useMaterial3: true,
      fontFamilyFallback: const ['Cedi'],
      colorScheme: colors,
      scaffoldBackgroundColor: colors.surface,
      textTheme: type,
      appBarTheme: AppBarTheme(
        backgroundColor: colors.surface,
        foregroundColor: colors.onSurface,
        systemOverlayStyle: overlays(brightness),
        centerTitle: false,
        toolbarHeight: 68,
        scrolledUnderElevation: 1,
        titleTextStyle: type.displayMedium,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colors.surfaceContainer,
        indicatorColor: colors.secondaryContainer,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => type.labelMedium!.copyWith(
            color: states.contains(WidgetState.selected)
                ? colors.onSurface
                : colors.onSurfaceVariant,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
          ),
        ),
      ),
      cardTheme: CardThemeData(
        color: colors.surfaceContainerLow,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surfaceContainerHigh,
        border: field,
        enabledBorder: field,
        focusedBorder: field.copyWith(
          borderSide: BorderSide(color: colors.primary, width: 2),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 16,
        ),
        hintStyle: type.bodyMedium!.copyWith(color: colors.onSurfaceVariant),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: colors.primary,
          foregroundColor: colors.onPrimary,
          minimumSize: const Size(48, 50),
          elevation: 0,
          shape: const StadiumBorder(),
          textStyle: type.titleLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 50),
          shape: const StadiumBorder(),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surfaceContainerLow,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colors.outlineVariant,
        thickness: 1,
        space: 0,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
    );
  }

  static TextTheme _buildTextTheme(Brightness brightness) {
    final Color textColor = brightness == Brightness.light
        ? AppColors.textPrimary
        : AppColors.darkTextPrimary;
    final Color secondaryColor = brightness == Brightness.light
        ? AppColors.textSecondary
        : AppColors.darkTextSecondary;

    return TextTheme(
      displayLarge: GoogleFonts.outfit(
        fontSize: 32,
        fontWeight: FontWeight.w700,
        color: textColor,
        letterSpacing: -0.5,
      ),
      displayMedium: GoogleFonts.outfit(
        fontSize: 28,
        fontWeight: FontWeight.w700,
        color: textColor,
        letterSpacing: -0.3,
      ),
      displaySmall: GoogleFonts.outfit(
        fontSize: 24,
        fontWeight: FontWeight.w600,
        color: textColor,
      ),
      headlineLarge: GoogleFonts.outfit(
        fontSize: 22,
        fontWeight: FontWeight.w600,
        color: textColor,
      ),
      headlineMedium: GoogleFonts.outfit(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        color: textColor,
      ),
      headlineSmall: GoogleFonts.outfit(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: textColor,
      ),
      titleLarge: GoogleFonts.outfit(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: textColor,
      ),
      titleMedium: GoogleFonts.outfit(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: textColor,
      ),
      titleSmall: GoogleFonts.outfit(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: secondaryColor,
      ),
      bodyLarge: GoogleFonts.outfit(
        fontSize: 16,
        fontWeight: FontWeight.w400,
        color: textColor,
      ),
      bodyMedium: GoogleFonts.outfit(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        color: textColor,
      ),
      bodySmall: GoogleFonts.outfit(
        fontSize: 12,
        fontWeight: FontWeight.w400,
        color: secondaryColor,
      ),
      labelLarge: GoogleFonts.outfit(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: textColor,
      ),
      labelMedium: GoogleFonts.outfit(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: secondaryColor,
      ),
      labelSmall: GoogleFonts.outfit(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        color: secondaryColor,
        letterSpacing: 0.5,
      ),
    );
  }
}
