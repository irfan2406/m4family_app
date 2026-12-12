import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:m4_mobile/presentation/providers/cp_shell_provider.dart';
import 'package:m4_mobile/presentation/widgets/main_shell.dart';

/// Routes to the current portal's Profile view.
///
/// There is no bare `/profile` route — the Profile screen is a shell tab in
/// each portal (Customer = index 3, CP = index 4) or the standalone
/// `/investor/profile` route. The profile sub-pages (app settings, family,
/// portfolio, premium checkout) are shared across all three portals, so the
/// correct destination is chosen from the current location prefix instead of
/// a hardcoded `/profile` (which threw "no routes for location: /profile").
void goToPortalProfile(BuildContext context, WidgetRef ref) {
  final loc = GoRouterState.of(context).uri.path;
  if (loc.startsWith('/cp')) {
    context.go('/home');
    ref.read(cpNavigationIndexProvider.notifier).state = 4;
  } else if (loc.startsWith('/investor')) {
    context.go('/investor/profile');
  } else {
    context.go('/home');
    ref.read(navigationProvider.notifier).state = 3;
  }
}
