import 'package:material_ui/material_ui.dart';

import '../../core/design_system/app_colors.dart';
import '../../core/design_system/app_spacing.dart';
import '../../core/utils/responsive_layout.dart';

class StudioNavItem {
  const StudioNavItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

/// Adaptive operator navigation: NavigationRail on tablet/desktop, NavigationBar on compact phones.
class StudioAdaptiveShell extends StatelessWidget {
  const StudioAdaptiveShell({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    required this.body,
    this.railHeader,
    this.railFooter,
    this.appBar,
  });

  final List<StudioNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Widget body;
  final Widget? railHeader;
  final Widget? railFooter;
  final PreferredSizeWidget? appBar;

  @override
  Widget build(BuildContext context) {
    final formFactor = ResponsiveLayout.formFactorOf(context);
    final isExpanded = formFactor != DeviceFormFactor.compactPhone;

    if (!isExpanded) {
      return Scaffold(
        appBar: appBar,
        body: SafeArea(child: body),
        bottomNavigationBar: NavigationBar(
          selectedIndex: selectedIndex,
          onDestinationSelected: onSelected,
          destinations: [
            for (final item in items)
              NavigationDestination(
                icon: Icon(item.icon),
                selectedIcon: Icon(item.selectedIcon),
                label: item.label,
              ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: appBar,
      body: Row(
        children: [
          NavigationRail(
            extended: formFactor == DeviceFormFactor.desktop,
            selectedIndex: selectedIndex,
            onDestinationSelected: onSelected,
            leading: railHeader != null
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.md,
                      horizontal: AppSpacing.sm,
                    ),
                    child: railHeader,
                  )
                : null,
            trailing: railFooter != null
                ? Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.md),
                        child: railFooter,
                      ),
                    ),
                  )
                : null,
            destinations: [
              for (final item in items)
                NavigationRailDestination(
                  icon: Icon(item.icon),
                  selectedIcon: Icon(item.selectedIcon),
                  label: Text(item.label),
                ),
            ],
          ),
          const VerticalDivider(width: 1, color: AppColors.hairlineBorder),
          Expanded(child: SafeArea(child: body)),
        ],
      ),
    );
  }
}
