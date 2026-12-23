import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';

/// The login page of the portal a session belonged to.
String loginPathForRole(String role) {
  switch (role.toLowerCase()) {
    case 'cp':
      return '/auth/cp/login';
    case 'investor':
      return '/investor/login';
    default:
      return '/login';
  }
}

/// When the server ends a session while the app is open (a 401, "Invalid or
/// expired token"), opens that portal's login page and says why. The sign-in
/// state has already been cleared by then (AuthNotifier).
class SessionExpiredScope extends ConsumerStatefulWidget {
  const SessionExpiredScope({
    super.key,
    required this.router,
    required this.child,
  });

  final GoRouter router;
  final Widget child;

  @override
  ConsumerState<SessionExpiredScope> createState() =>
      _SessionExpiredScopeState();
}

class _SessionExpiredScopeState extends ConsumerState<SessionExpiredScope> {
  AuthNotifier? _notifier;
  StreamSubscription<String>? _sub;

  void _onExpired(String role) {
    // Why it ended, when the server said more than "expired" (an investor
    // who must set a password first).
    final message =
        _notifier?.takeEndMessage() ??
        'Your session has expired. Please sign in again.';
    widget.router.go(loginPathForRole(role));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(message)));
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final notifier = ref.watch(authProvider.notifier);
    if (!identical(notifier, _notifier)) {
      _sub?.cancel();
      _notifier = notifier;
      _sub = notifier.sessionExpired.listen(_onExpired);
    }
    return widget.child;
  }
}
