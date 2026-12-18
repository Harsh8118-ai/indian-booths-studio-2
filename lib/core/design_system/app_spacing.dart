/// Consistent 4pt/8pt spacing scale, radii, and accessible touch-target tokens.
abstract final class AppSpacing {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;
  static const double xxxl = 64;

  // Radii
  static const double radiusSm = 8;
  static const double radiusMd = 12;
  static const double radiusLg = 16;
  static const double radiusXl = 24;
  static const double radiusPill = 999;

  // Minimum touchscreen interactive height (commercial kiosk friendly)
  static const double minTouchTarget = 48;
  static const double kioskButtonHeight = 56;
  static const double cardBorderWidth = 1;
}
