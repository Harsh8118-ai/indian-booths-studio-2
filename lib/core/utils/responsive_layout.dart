import 'package:flutter/widgets.dart';

enum DeviceFormFactor { compactPhone, tablet, desktop }

/// Responsive layout breakpoints supporting phones, booth tablets, and desktop.
abstract final class ResponsiveLayout {
  static const double tabletBreakpoint = 600;
  static const double desktopBreakpoint = 1080;

  static DeviceFormFactor formFactorOf(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= desktopBreakpoint) return DeviceFormFactor.desktop;
    if (width >= tabletBreakpoint) return DeviceFormFactor.tablet;
    return DeviceFormFactor.compactPhone;
  }

  static bool isCompact(BuildContext context) =>
      formFactorOf(context) == DeviceFormFactor.compactPhone;

  static bool isExpanded(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= tabletBreakpoint;
}
