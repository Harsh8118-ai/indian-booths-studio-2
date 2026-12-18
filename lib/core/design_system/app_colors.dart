import 'package:material_ui/material_ui.dart';

/// Indian Booths Studio refined light colour palette.
///
/// Follows the brand direction: ivory/off-white backgrounds, charcoal
/// typography, warm grey surfaces, and muted olive as a restrained accent.
abstract final class AppColors {
  // Backgrounds & Surfaces
  static const Color ivoryBackground = Color(0xFFFAF8F5);
  static const Color ivoryElevated = Color(0xFFFFFFFF);
  static const Color warmGreySurface = Color(0xFFEFECE5);
  static const Color warmGreyContainer = Color(0xFFE6E1D8);
  static const Color hairlineBorder = Color(0xFFD9D3C7);

  // Typography & Ink
  static const Color charcoalInk = Color(0xFF1C1C1A);
  static const Color charcoalSecondary = Color(0xFF4D4C46);
  static const Color mutedInk = Color(0xFF77746B);

  // Restrained Muted Olive Accent
  static const Color mutedOlive = Color(0xFF5C6B50);
  static const Color mutedOliveDark = Color(0xFF46533C);
  static const Color mutedOliveSoft = Color(0xFFE9EEE4);
  static const Color onOlive = Color(0xFFFAF8F5);

  // Semantic Status Tones (restrained for light luxury UI)
  static const Color statusSuccess = Color(0xFF3A6A4B);
  static const Color statusSuccessSoft = Color(0xFFE5F0E8);
  static const Color statusWarning = Color(0xFF966824);
  static const Color statusWarningSoft = Color(0xFFF6EFE2);
  static const Color statusError = Color(0xFFA2443A);
  static const Color statusErrorSoft = Color(0xFFF6E7E5);
  static const Color statusNeutral = Color(0xFF66635B);
  static const Color statusNeutralSoft = Color(0xFFECEAE4);
}
