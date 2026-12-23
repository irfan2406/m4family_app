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
import 'package:m4_mobile/presentation/widgets/nav_auto_hide.dart';
import 'package:m4_mobile/presentation/widgets/shell_back.dart';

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

  /// The bar slides away while a page scrolls down (see nav_auto_hide.dart).
  final _navHide = NavAutoHideController();

  @override
  void dispose() {
    _navHide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final idx = ref.watch(cpNavigationIndexProvider);
    // A new tab always starts with the bar on screen.
    ref.listen(cpNavigationIndexProvider, (_, _) => _navHide.show());

    // Home (0) & Projects (2) are the deep-green "showcase" screens (white
    // typography); the rest stay cream with green typography.
    Widget showcase(Widget child) =>
        Theme(data: M4Theme.darkTheme, child: child);

    // Web AppShell CP bar: Home, Tracker, Projects, Support, Profile — plus
    // Who We Are (tab 5), shown after Projects (see CpBottomNav.tabOrder).
    final screens = [
      showcase(const CpHomeScreen()),
      const CpTrackerScreen(embeddedInShell: true),
      showcase(const ProjectListScreen(cpCatalogMode: true, embedded: true)),
      const SupportScreen(),
      const CpProfileScreen(),
      AboutScreen(
        embedded: true,
        shellIndexProvider: cpNavigationIndexProvider,
        shellTabIndex: CpBottomNav.whoWeAreTab,
      ),
    ];

    // Nav + scaffold follow the active tab's surface.
    ThemeData themeOf(int i) =>
        (i == 0 || i == 2) ? M4Theme.darkTheme : M4Theme.lightTheme;
    final navTheme = themeOf(idx);

    return ShellBackScope(
      tabProvider: cpNavigationIndexProvider,
      drawerOpen: _isDrawerOpen,
      child: Scaffold(
        backgroundColor: navTheme.scaffoldBackgroundColor,
        drawer: const CpSidebarMenu(),
        onDrawerChanged: (isOpen) {
          setState(() => _isDrawerOpen = isOpen);
          if (!isOpen) _navHide.show();
        },
        // Content runs to the bottom edge behind the floating pill, so scrolling
        // reads as full-screen. Each tab carries 96px trailing clearance so the
        // last card still comes to rest above the bar.
        extendBody: true,
        // A sideways swipe slides to the next tab. It sets the same provider the
        // bottom bar sets, so no second navigation path is introduced.
        body: NavAutoHideListener(
          controller: _navHide,
          child: NavSwipe(
            index: idx,
            order: CpBottomNav.tabOrder,
            onIndexChanged: (i) =>
                ref.read(cpNavigationIndexProvider.notifier).state = i,
            backgroundOf: (i) => themeOf(i).scaffoldBackgroundColor,
            children: screens,
          ),
        ),
        bottomNavigationBar: _isDrawerOpen
            ? null
            : NavAutoHideBar(
                controller: _navHide,
                child: Theme(
                  data: navTheme,
                  child: CpBottomNav(
                    currentIndex: idx,
                    onTap: (i) =>
                        ref.read(cpNavigationIndexProvider.notifier).state = i,
                  ),
                ),
              ),
      ),
    );
  }
}
