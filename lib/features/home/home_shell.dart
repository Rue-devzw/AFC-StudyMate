import 'package:afc_studymate/data/providers/user_providers.dart';
import 'package:afc_studymate/features/bible/bible_screen.dart';
import 'package:afc_studymate/features/home/widgets/premium_bottom_bar.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class HomeShell extends ConsumerWidget {
  const HomeShell({required this.shell, super.key});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(userProfileProvider);

    return profileAsync.when(
      data: (profile) {
        final navItems = <PremiumNavItem>[
          const PremiumNavItem(
            label: 'Today',
            icon: Icons.wb_sunny_outlined,
            activeIcon: Icons.wb_sunny,
          ),
          const PremiumNavItem(
            label: 'Study',
            icon: Icons.school_outlined,
            activeIcon: Icons.school,
          ),
          const PremiumNavItem(
            label: 'My Study',
            icon: Icons.auto_stories_outlined,
            activeIcon: Icons.auto_stories,
          ),
          const PremiumNavItem(
            label: 'Bible',
            icon: Icons.menu_book_outlined,
            activeIcon: Icons.menu_book,
          ),
          const PremiumNavItem(
            label: 'Settings',
            icon: Icons.settings_outlined,
            activeIcon: Icons.settings,
          ),
        ];

        return Scaffold(
          body: shell,
          bottomNavigationBar:
              shell.currentIndex == 3 &&
                  ref.watch(readerFocusProvider(profile.userId))
              ? null
              : PremiumBottomBar(
                  shell: shell,
                  items: navItems,
                ),
        );
      },
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (err, stack) => Scaffold(
        body: Center(child: Text('Error: $err')),
      ),
    );
  }
}
