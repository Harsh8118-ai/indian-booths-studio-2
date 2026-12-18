import 'package:material_ui/material_ui.dart';

class GuestKioskPalette {
  const GuestKioskPalette({required this.background, required this.surface, required this.accent, required this.accentSoft, required this.foreground, required this.muted});
  final Color background;
  final Color surface;
  final Color accent;
  final Color accentSoft;
  final Color foreground;
  final Color muted;

  static GuestKioskPalette fromName(String? name) {
    switch (name) {
      case 'midnight':
        return const GuestKioskPalette(background: Color(0xFF182332), surface: Color(0xFF243448), accent: Color(0xFF9CB7D8), accentSoft: Color(0xFF344B63), foreground: Color(0xFFF4F6FA), muted: Color(0xFFB8C4D2));
      case 'blush':
        return const GuestKioskPalette(background: Color(0xFFFFF3F2), surface: Color(0xFFFFFFFF), accent: Color(0xFFB96F7D), accentSoft: Color(0xFFF6DDE0), foreground: Color(0xFF38272B), muted: Color(0xFF80656B));
      case 'emerald':
        return const GuestKioskPalette(background: Color(0xFFF0F5F0), surface: Color(0xFFFFFFFF), accent: Color(0xFF4D806B), accentSoft: Color(0xFFDCEAE0), foreground: Color(0xFF23352C), muted: Color(0xFF62796C));
      case 'champagne':
        return const GuestKioskPalette(background: Color(0xFFFAF5EB), surface: Color(0xFFFFFFFF), accent: Color(0xFFB18A50), accentSoft: Color(0xFFF0E5D1), foreground: Color(0xFF382F23), muted: Color(0xFF7C705D));
      default:
        return const GuestKioskPalette(background: Color(0xFFF7F5EF), surface: Color(0xFFFFFFFF), accent: Color(0xFF78835B), accentSoft: Color(0xFFE8EBDD), foreground: Color(0xFF292B25), muted: Color(0xFF6F7168));
    }
  }
}