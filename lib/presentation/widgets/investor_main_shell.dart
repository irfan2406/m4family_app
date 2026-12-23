import 'package:m4_mobile/presentation/widgets/nav_swipe.dart';
import 'package:flutter/material.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m4_mobile/presentation/providers/investor_shell_provider.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_home_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_profile_screen.dart';
import 'package:m4_mobile/presentation/screens/projects/project_list_screen.dart';
import 'package:m4_mobile/presentation/screens/support/support_screen.dart';
import 'package:m4_mobile/presentation/screens/about/about_screen.dart';
import 'package:m4_mobile/presentation/widgets/investor_bottom_nav.dart';
import 'package:m4_mobile/presentation/widgets/investor_sidebar_menu.dart';
import 'package:m4_mobile/presentation/widgets/nav_auto_hide.dart';
import 'package:m4_mobile/presentation/widgets/shell_back.dart';

/// Investor shell: web `InvestorBottomNav` + `InvestorSidebar` (drawer).
/// Tabs: 0 Home, 1 Projects, 2 Support, 3 Profile, 4 Who We Are (shown
/// mid-bar, see [InvestorBottomNav.tabOrder]).
class InvestorMainShell extends ConsumerStatefulWidget {
  const InvestorMainShell({super.key});

  @override
  ConsumerState<InvestorMainShell> createState() => _InvestorMainShellState();
}

class _InvestorMainShellState extends ConsumerState<InvestorMainShell> {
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
    final idx = ref.watch(investorNavigationIndexProvider);
    // A new tab always starts with the bar on screen.
    ref.listen(investorNavigationIndexProvider, (_, _) => _navHide.show());

    // Home (0) & Projects (1) are the deep-green "showcase" screens (white
    // typography); Support/Profile stay cream with green typography.
    Widget showcase(Widget child) =>
        Theme(data: M4Theme.darkTheme, child: child);

    final screens = [
      showcase(const InvestorHomeScreen()),
      showcase(const ProjectListScreen(embedded: true)),
      const SupportScreen(),
      const InvestorProfileScreen(),
      AboutScreen(
        embedded: true,
        shellIndexProvider: investorNavigationIndexProvider,
        shellTabIndex: InvestorBottomNav.whoWeAreTab,
      ),
    ];

    // Nav + scaffold follow the active tab's surface.
    ThemeData themeOf(int i) => (i == 0 || i == 1)
        ? M4Theme.darkTheme
        // Investor light tabs sit on a deeper warm greige than the other
        // portals' cream, so the cream cards read as raised surfaces.
        : M4Theme.lightTheme.copyWith(
            scaffoldBackgroundColor: const Color(0xFFD4CFBC),
          );
    final navTheme = themeOf(idx);

    return ShellBackScope(
      tabProvider: investorNavigationIndexProvider,
      drawerOpen: _isDrawerOpen,
      child: Scaffold(
        backgroundColor: navTheme.scaffoldBackgroundColor,
        drawer: const InvestorSidebarMenu(),
        onDrawerChanged: (isOpen) {
          setState(() => _isDrawerOpen = isOpen);
          if (!isOpen) _navHide.show();
        },
        // extendBody: the body runs the full height behind the floating pill, so
        // no reserved slot is left around it. Reserving one (extendBody: false)
        // filled the pill's own float margins with the page background, showing
        // as a green band around and below the bar and costing the page that
        // height. Matches the customer/CP/guest shells.
        extendBody: true,
        // A sideways swipe slides to the next tab. It sets the same provider the
        // bottom bar sets, so no second navigation path is introduced.
        body: NavAutoHideListener(
          controller: _navHide,
          child: NavSwipe(
            index: idx,
            order: InvestorBottomNav.tabOrder,
            onIndexChanged: (i) =>
                ref.read(investorNavigationIndexProvider.notifier).state = i,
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
                  child: InvestorBottomNav(
                    currentIndex: idx,
                    onTap: (i) =>
                        ref
                                .read(investorNavigationIndexProvider.notifier)
                                .state =
                            i,
                  ),
                ),
              ),
      ),
    );
  }
}
