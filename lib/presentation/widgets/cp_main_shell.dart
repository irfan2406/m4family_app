import 'package:m4_mobile/presentation/widgets/lazy_indexed_stack.dart';
import 'package:m4_mobile/presentation/widgets/nav_swipe.dart';
import 'package:flutter/material.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m4_mobile/presentation/providers/cp_shell_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_home_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_profile_screen.dart';
import 'package:m4_mobile/presentation/screens/projects/project_list_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_tracker_screen.dart';
import 'package:m4_mobile/presentation/screens/support/support_screen.dart';
import 'package:m4_mobile/presentation/screens/about/about_screen.dart';
import 'package:m4_mobile/presentation/widgets/cp_bottom_nav.dart';
import 'package:m4_mobile/presentation/widgets/cp_sidebar_menu.dart';

/// Channel Partner shell: web `CPBottomNav` + `CPSidebar` (drawer).
class CpMainShell extends ConsumerStatefulWidget {
  const CpMainShell({super.key});

  @override
  ConsumerState<CpMainShell> createState() => _CpMainShellState();
}

class _CpMainShellState extends ConsumerState<CpMainShell> {
  /// The floating nav is a platform view the drawer's scrim cannot dim, and
  /// the drawer panel is itself translucent, so leaving the bar up shows it
  /// glowing through an open menu. The customer and guest shells already drop
  /// it for the same reason.
  bool _isDrawerOpen = false;

  @override
  Widget build(BuildContext context) {
    final idx = ref.watch(cpNavigationIndexProvider);

    // Home (0) & Projects (2) are the deep-green "showcase" screens (white
    // typography); the rest stay cream with green typography.
    Widget showcase(Widget child) =>
        Theme(data: M4Theme.darkTheme, child: child);

    // Web AppShell CP bar: Home, Tracker, Projects, Support, Profile — plus
    // Who We Are (tab 5), shown after Projects (see CpBottomNav.tabOrder).
    final screens = [
      showcase(const CpHomeScreen()),
      const CpTrackerScreen(embeddedInShell: true),
      showcase(const ProjectListScreen(cpCatalogMode: true)),
      const SupportScreen(),
      const CpProfileScreen(),
      AboutScreen(
        embedded: true,
        shellIndexProvider: cpNavigationIndexProvider,
        shellTabIndex: CpBottomNav.whoWeAreTab,
      ),
    ];

    // Nav + scaffold follow the active tab's surface.
    final ThemeData navTheme = (idx == 0 || idx == 2)
        ? M4Theme.darkTheme
        : M4Theme.lightTheme;

    return Scaffold(
      backgroundColor: navTheme.scaffoldBackgroundColor,
      drawer: const CpSidebarMenu(),
      onDrawerChanged: (isOpen) => setState(() => _isDrawerOpen = isOpen),
      // Content runs to the bottom edge behind the floating pill, so scrolling
      // reads as full-screen. Each tab carries 96px trailing clearance so the
      // last card still comes to rest above the bar.
      extendBody: true,
      // Horizontal fling moves a tab. It sets the same provider the bottom
      // bar sets, so no second navigation path is introduced.
      body: NavSwipe(
        index: idx,
        count: screens.length,
        order: CpBottomNav.tabOrder,
        onIndexChanged: (i) =>
            ref.read(cpNavigationIndexProvider.notifier).state = i,
        child: LazyIndexedStack(index: idx, children: screens),
      ),
      bottomNavigationBar: _isDrawerOpen
          ? null
          : Theme(
              data: navTheme,
              child: CpBottomNav(
                currentIndex: idx,
                onTap: (i) =>
                    ref.read(cpNavigationIndexProvider.notifier).state = i,
              ),
            ),
    );
  }
}
