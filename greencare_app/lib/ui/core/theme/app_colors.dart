import 'package:flutter/material.dart';

/// Calibrated palette (design-taste rules): neutral sage-grey surfaces,
/// a single desaturated emerald accent, semantic amber/crimson for status.
/// No pure black, no neon glows, no purple gradients.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.canvas,
    required this.surface,
    required this.surfaceMuted,
    required this.hairline,
    required this.ink,
    required this.inkMuted,
    required this.inkFaint,
    required this.accent,
    required this.accentSoft,
    required this.onAccent,
    required this.warning,
    required this.warningSoft,
    required this.critical,
    required this.criticalSoft,
    required this.water,
    required this.shadow,
  });

  final Color canvas;
  final Color surface;
  final Color surfaceMuted;
  final Color hairline;
  final Color ink;
  final Color inkMuted;
  final Color inkFaint;
  final Color accent;
  final Color accentSoft;
  final Color onAccent;
  final Color warning;
  final Color warningSoft;
  final Color critical;
  final Color criticalSoft;
  final Color water;
  final Color shadow;

  static const light = AppColors(
    canvas: Color(0xFFF3F5F0),
    surface: Color(0xFFFFFFFF),
    surfaceMuted: Color(0xFFE9ECE6),
    hairline: Color(0xFFD8DDD6),
    ink: Color(0xFF0D1310),
    inkMuted: Color(0xFF535D57),
    inkFaint: Color(0xFF838E87),
    accent: Color(0xFF146C4E),
    accentSoft: Color(0xFFD9EDE4),
    onAccent: Color(0xFFF5FAF7),
    warning: Color(0xFFA9661B),
    warningSoft: Color(0xFFF6E9D6),
    critical: Color(0xFFB3261E),
    criticalSoft: Color(0xFFF7E1DE),
    water: Color(0xFF2E6A85),
    shadow: Color(0x180D281D),
  );

  static const dark = AppColors(
    canvas: Color(0xFF090C0A),
    surface: Color(0xFF111613),
    surfaceMuted: Color(0xFF181F1B),
    hairline: Color(0xFF232D27),
    ink: Color(0xFFECF1ED),
    inkMuted: Color(0xFF9EA9A2),
    inkFaint: Color(0xFF6A756E),
    accent: Color(0xFF3CC28E),
    accentSoft: Color(0xFF163327),
    onAccent: Color(0xFF071710),
    warning: Color(0xFFE5A448),
    warningSoft: Color(0xFF302415),
    critical: Color(0xFFF27066),
    criticalSoft: Color(0xFF381A18),
    water: Color(0xFF6BB0CF),
    shadow: Color(0x70000000),
  );

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      canvas: l(canvas, other.canvas),
      surface: l(surface, other.surface),
      surfaceMuted: l(surfaceMuted, other.surfaceMuted),
      hairline: l(hairline, other.hairline),
      ink: l(ink, other.ink),
      inkMuted: l(inkMuted, other.inkMuted),
      inkFaint: l(inkFaint, other.inkFaint),
      accent: l(accent, other.accent),
      accentSoft: l(accentSoft, other.accentSoft),
      onAccent: l(onAccent, other.onAccent),
      warning: l(warning, other.warning),
      warningSoft: l(warningSoft, other.warningSoft),
      critical: l(critical, other.critical),
      criticalSoft: l(criticalSoft, other.criticalSoft),
      water: l(water, other.water),
      shadow: l(shadow, other.shadow),
    );
  }
}

extension AppColorsX on BuildContext {
  AppColors get colors => Theme.of(this).extension<AppColors>()!;
}
