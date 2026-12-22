import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/cp_shell_provider.dart';
import 'package:m4_mobile/presentation/providers/investor_shell_provider.dart';
import 'package:m4_mobile/presentation/widgets/cp_bottom_nav.dart';
import 'package:m4_mobile/presentation/widgets/guest_main_shell.dart';
import 'package:m4_mobile/presentation/widgets/investor_bottom_nav.dart';
import 'package:m4_mobile/presentation/widgets/m4_bottom_nav.dart';
import 'package:m4_mobile/presentation/widgets/nav_auto_hide.dart';
import 'package:m4_mobile/presentation/widgets/main_shell.dart';
import 'package:m4_mobile/presentation/widgets/navigation_pill.dart';

/// The bottom nav belonging to the signed-in account's portal.
///
/// Screens pushed out of a shell — the Support Hub's destinations, WHO WE ARE,
/// the booking flows — each drew the customer [NavigationPill] regardless of
/// which portal opened them, and its taps set [navigationProvider], the
/// CUSTOMER shell's index. So a Channel Partner who tapped it was carried into
/// another portal, and the bar itself was visibly the wrong one (four icons
/// instead of CP's five).
///
/// This picks the nav — and the shell index it drives — from the account's
/// role, so a pushed screen keeps the portal it was opened from.
class PortalBottomNav extends ConsumerWidget {
  const PortalBottomNav({
    super.key,
    this.currentIndex = -1,
    this.whoWeAre = false,
  });

  /// -1 leaves every tab unselected, which is what a pushed screen wants: it
  /// is not one of the shell's tabs.
  final int currentIndex;

  /// The screen is WHO WE ARE opened from the menu: light up the portal's own
  /// WHO WE ARE tab, which every portal's bar carries.
  final bool whoWeAre;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bar = _bar(context, ref);
    // Inside a [NavAutoHideScope] the bar slides away while the page scrolls
    // down, like the main tabs' bar; elsewhere it stays put.
    final hide = NavAutoHideScope.maybeOf(context);
    return hide == null ? bar : NavAutoHideBar(controller: hide, child: bar);
  }

  Widget _bar(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(
      authProvider.select((s) => s.status == AuthStatus.authenticated),
    );
    final role = ref.watch(
      authProvider.select(
        (s) => s.user?['role']?.toString().toLowerCase() ?? '',
      ),
    );

    void goToTab(StateProvider<int> shellIndex, int i) {
      ref.read(shellIndex.notifier).state = i;
      Navigator.of(context).popUntil((r) => r.isFirst);
    }

    // A visitor has no role at all, so this has to come before the switch —
    // otherwise guest fell through to the customer pill.
    if (!signedIn) {
      return M4BottomNav(
        icons: guestNavIcons,
        // The guest bar's WHO WE ARE is its tab 2.
        currentIndex: whoWeAre ? 2 : currentIndex,
        onTap: (i) => goToTab(guestNavigationProvider, i),
      );
    }

    switch (role) {
      case 'cp':
        return CpBottomNav(
          currentIndex: whoWeAre ? CpBottomNav.whoWeAreTab : currentIndex,
          onTap: (i) => goToTab(cpNavigationIndexProvider, i),
        );
      case 'investor':
        return InvestorBottomNav(
          currentIndex: whoWeAre ? InvestorBottomNav.whoWeAreTab : currentIndex,
          onTap: (i) => goToTab(investorNavigationIndexProvider, i),
        );
      default:
        return NavigationPill(
          currentIndex: whoWeAre ? NavigationPill.whoWeAreTab : currentIndex,
          onTap: (i) => goToTab(navigationProvider, i),
        );
    }
  }
}
