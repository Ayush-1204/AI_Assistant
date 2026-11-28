import 'package:flutter/material.dart';

/// Single source of truth for the Noir look. Prefer these over raw Color/size literals so every
/// page shares the same surfaces, borders, radii, type scale and accent.
class AppColors {
  AppColors._();

  // Surfaces (darkest -> lightest)
  static const Color bg = Color(0xFF000000);
  static const Color sidebar = Color(0xFF0D0D0F);
  static const Color surface = Color(0xFF121214);
  static const Color surfaceRaised = Color(0xFF1A1A1C);
  static const Color menu = Color(0xFF2C2C2E);

  // Hairlines
  static final Color border = Colors.white.withValues(alpha: 0.06);
  static final Color borderStrong = Colors.white.withValues(alpha: 0.12);

  // Text tiers
  static const Color textPrimary = Colors.white;
  static final Color textSecondary = Colors.white.withValues(alpha: 0.6);
  static final Color textTertiary = Colors.white.withValues(alpha: 0.4);

  // The one accent
  static const Color accent = Color(0xFF7B8CDE);
  static final Color accentSoft = accent.withValues(alpha: 0.15);

  // Status
  static const Color success = Color(0xFF4CAF50);
  static const Color danger = Color(0xFFEF5350);
  static const Color warning = Color(0xFFFFB300);
}

class AppRadius {
  AppRadius._();
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double pill = 999;
}

class AppSpace {
  AppSpace._();
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;
}

class AppBlur {
  AppBlur._();
  static const double card = 16;
  static const double overlay = 24;
}

/// Motion reused from timings that already exist in the app (no new durations).
class AppMotion {
  AppMotion._();
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration medium = Duration(milliseconds: 400);
  static const Curve curve = Curves.easeOutCubic;
}

class AppText {
  AppText._();

  static const TextStyle pageTitle = TextStyle(
      fontSize: 28, fontWeight: FontWeight.w600, letterSpacing: -0.5, color: AppColors.textPrimary, height: 1.2);
  static const TextStyle sectionTitle =
      TextStyle(fontSize: 18, fontWeight: FontWeight.w600, letterSpacing: -0.2, color: AppColors.textPrimary);
  static const TextStyle cardTitle =
      TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary);
  static const TextStyle body = TextStyle(fontSize: 14, height: 1.5, color: AppColors.textPrimary);
  static const TextStyle bodySmall = TextStyle(fontSize: 13, height: 1.45, color: AppColors.textPrimary);
  static const TextStyle caption = TextStyle(fontSize: 12, color: AppColors.textPrimary);
  static const TextStyle overline =
      TextStyle(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1.2, color: AppColors.textPrimary);
}
