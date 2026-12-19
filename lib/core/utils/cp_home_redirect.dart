import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:m4_mobile/presentation/providers/cp_shell_provider.dart';

/// `/cp/dashboard` was an early partner landing page that was never updated:
/// a stock photo instead of the Admin Panel pictures, covering its own
/// title. Everything that still sends a partner there (back after changing a
/// password, the end of a booking, ...) lands on the partner Home tab instead.
String cpHomeRedirect(BuildContext context, GoRouterState state) {
  final tab = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(cpNavigationIndexProvider.notifier);
  if (tab.state != 0) {
    // A provider may not change while widgets are being built.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => tab.state = 0);
    } else {
      tab.state = 0;
    }
  }
  return '/home';
}
