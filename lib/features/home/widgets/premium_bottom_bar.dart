import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class PremiumBottomBar extends StatelessWidget {
  const PremiumBottomBar({required this.shell, required this.items, super.key});
  final StatefulNavigationShell shell;
  final List<PremiumNavItem> items;

  @override
  Widget build(BuildContext context) => NavigationBar(
    selectedIndex: shell.currentIndex,
    onDestinationSelected: (index) =>
        shell.goBranch(index, initialLocation: index == shell.currentIndex),
    destinations: [
      for (final item in items)
        NavigationDestination(
          label: item.label,
          icon: Icon(item.icon),
          selectedIcon: Icon(item.activeIcon),
        ),
    ],
  );
}

class PremiumNavItem {
  const PremiumNavItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
}
