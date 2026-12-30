import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:m4_mobile/core/services/push_notifications.dart';
import 'package:m4_mobile/data/models/notification_model.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/live_sync_provider.dart';
import 'package:m4_mobile/presentation/providers/notification_provider.dart';
import 'package:m4_mobile/presentation/providers/rewards_wallet_provider.dart';

/// Connects phone pop-ups ([PushNotifications]) to the signed-in session.
///
/// * Signing in — or opening the app with a saved session — sends this
///   phone's token to the server; so does every FCM token change. A failed
///   send (offline start-up) is retried when the app comes back to the
///   foreground. Removal happens in `AuthNotifier.logout` and before account
///   deletion.
/// * A pop-up arriving while the app is open refreshes the Notifications list.
/// * A tapped pop-up opens that portal's Notifications page, or the ticket
///   chat for a support reply (`type: TICKET_REPLY` + `ticketId`), or a
///   partner's Payment Tracker for a commission answer (`type:
///   COMMISSION_APPROVED` / `COMMISSION_DECLINED` + `bookingId`). When the
///   tap launched the app, it waits for the splash to hand over to `/home`.
class PushNotificationsScope extends ConsumerStatefulWidget {
  const PushNotificationsScope({
    super.key,
    required this.router,
    required this.child,
  });

  final GoRouter router;
  final Widget child;

  @override
  ConsumerState<PushNotificationsScope> createState() =>
      _PushNotificationsScopeState();
}

class _PushNotificationsScopeState extends ConsumerState<PushNotificationsScope>
    with WidgetsBindingObserver {
  bool _registered = false;
  bool _registering = false;
  Map<String, dynamic>? _pendingTap;

  bool get _signedIn =>
      ref.read(authProvider).status == AuthStatus.authenticated;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.router.routerDelegate.addListener(_openPendingTap);

    ref.listenManual<AuthState>(authProvider, (prev, next) {
      final signedIn = next.status == AuthStatus.authenticated;
      if (!signedIn) {
        _registered = false;
      } else if (prev?.status != AuthStatus.authenticated) {
        _register();
      }
      _openPendingTap();
    }, fireImmediately: true);

    PushNotifications.setForegroundHandler((data) {
      // A silent SYNC push (`{type: "SYNC", topics: "bookings,documents"}`)
      // is no message: nothing to show or fetch, just fresh data. Another
      // person's personal topics are dropped (its `userId`).
      if ((data['type'] ?? '').toString().toUpperCase() == 'SYNC') {
        final topics = syncTopicsForUser(data, ref.read(authProvider).user);
        if (topics.isNotEmpty) {
          final last = ref.read(syncPushProvider);
          ref.read(syncPushProvider.notifier).state = LiveSyncEvent(
            last.version + 1,
            topics,
          );
        }
        return;
      }
      if (_signedIn) {
        ref.read(notificationProvider.notifier).fetchNotifications();
        // Points given, or a redemption approved / rejected (points back):
        // an open Referral or Profile page shows the new balance.
        if (NotificationModel.isPointsType(data['type']?.toString())) {
          ref.invalidate(rewardsWalletPointsProvider);
        }
      }
    });
    PushNotifications.setTokenRefreshHandler(() {
      if (_signedIn) _register(force: true);
    });
    PushNotifications.setTapHandler((data) {
      _pendingTap = data;
      _openPendingTap();
    });
  }

  @override
  void dispose() {
    PushNotifications.setTapHandler(null);
    PushNotifications.setForegroundHandler(null);
    PushNotifications.setTokenRefreshHandler(null);
    widget.router.routerDelegate.removeListener(_openPendingTap);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _signedIn && !_registered) {
      _register();
    }
  }

  Future<void> _register({bool force = false}) async {
    if (_registering || (_registered && !force)) return;
    _registering = true;
    try {
      final ok = await PushNotifications.register(ref.read(apiClientProvider));
      // Signed out while the request was in flight: logout removes the phone.
      if (mounted && _signedIn) _registered = ok;
    } finally {
      _registering = false;
    }
  }

  void _openPendingTap() {
    final data = _pendingTap;
    if (data == null || !mounted) return;
    final auth = ref.read(authProvider);
    final location = widget.router.routerDelegate.currentConfiguration.uri.path;
    // Still on the splash: the session check and its jump to /home would
    // replace anything opened now.
    if (!auth.bootstrapped || location.isEmpty || location == '/onboarding') {
      return;
    }
    _pendingTap = null;
    if (auth.status != AuthStatus.authenticated) return;

    final role = (auth.user?['role'] ?? auth.role ?? '')
        .toString()
        .toLowerCase();
    final portal = role == 'investor'
        ? '/investor'
        : role == 'cp'
        ? '/cp'
        : '';
    final ticketId = data['ticketId']?.toString() ?? '';
    final referralClosed = NotificationModel.isReferralClosed(
      type: data['type']?.toString(),
      link: data['link']?.toString(),
    )
        ? NotificationModel.referralClosedLocation(role)
        : null;
    // Points given, or a redemption approved / rejected → POINT HISTORY.
    final points = NotificationModel.isPointsType(data['type']?.toString())
        ? NotificationModel.pointsHistoryLocation(role)
        : null;
    // "Your referral has booked" → that portal's closed referrals.
    final target = data['type'] == 'TICKET_REPLY' && ticketId.isNotEmpty
        ? '$portal/support/tickets/$ticketId'
        : referralClosed ??
              points ??
              (portal == '/cp' &&
              NotificationModel.isCommissionType(data['type']?.toString())
                  ? NotificationModel.commissionLocation(data['bookingId'])
                  : '$portal/notifications');

    ref.read(notificationProvider.notifier).fetchNotifications();
    // Not from inside the router's own change notification.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.router.push(target);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
