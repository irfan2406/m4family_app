import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/cp_shell_provider.dart';
import 'package:m4_mobile/presentation/providers/investor_shell_provider.dart';
import 'package:m4_mobile/presentation/widgets/guest_main_shell.dart';
import 'package:m4_mobile/presentation/widgets/main_shell.dart';

/// Every portal opens on its Home tab after signing out and back in.
///
/// Each portal keeps the open tab in an app-wide value (customer
/// [navigationProvider], partner [cpNavigationIndexProvider], investor
/// [investorNavigationIndexProvider], guest [guestNavigationProvider]), and
/// every sign-in lands on /home, which shows the portal on that tab. Nothing
/// reset it, so someone who logged out from Profile (or any other tab) came
/// back to Profile after signing in again.
///
/// The tabs go back to Home whenever the session ends — the LOGOUT buttons,
/// deleting the account, logging out of all devices, or the server ending the
/// session — and again when someone signs in from a login page. The start-up
/// check that restores a session the app was already in does not count (the
/// app has not finished starting then), and a page opened from a tapped phone
/// notification is pushed on top, so it is not affected.
class HomeTabOnSignInScope extends ConsumerStatefulWidget {
  const HomeTabOnSignInScope({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<HomeTabOnSignInScope> createState() =>
      _HomeTabOnSignInScopeState();
}

class _HomeTabOnSignInScopeState extends ConsumerState<HomeTabOnSignInScope> {
  @override
  void initState() {
    super.initState();
    ref.listenManual<AuthState>(authProvider, (previous, next) {
      if (previous == null) return;
      final wasIn = previous.status == AuthStatus.authenticated;
      final isIn = next.status == AuthStatus.authenticated;
      final signedOut = wasIn && !isIn;
      final signedIn = !wasIn && isIn && previous.bootstrapped;
      if (signedOut || signedIn) resetPortalTabs(ref);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Puts every portal back on its Home tab (tab 0).
void resetPortalTabs(WidgetRef ref) {
  ref.read(navigationProvider.notifier).state = 0;
  ref.read(previousNavigationProvider.notifier).state = 0;
  ref.read(cpNavigationIndexProvider.notifier).state = 0;
  ref.read(investorNavigationIndexProvider.notifier).state = 0;
  ref.read(guestNavigationProvider.notifier).state = 0;
}
