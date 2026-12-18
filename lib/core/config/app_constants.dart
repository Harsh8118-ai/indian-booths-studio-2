/// Application-wide immutable constants and print geometry standards.
abstract final class AppConstants {
  static const String appName = 'Indian Booths Studio';
  static const String brandOwner = 'Indian Booths';
  static const String appVersion = '1.0.0-alpha.1';

  /// Standard 4x6 inch print at 300 DPI.
  static const int standardPrintWidthPx = 1200;
  static const int standardPrintHeightPx = 1800;

  /// Photo strip 2x6 inch print at 300 DPI.
  static const int stripPrintWidthPx = 600;
  static const int stripPrintHeightPx = 1800;

  static const int printDpi = 300;
  static const int minPinLength = 4;
  static const int maxPinLength = 6;
}
