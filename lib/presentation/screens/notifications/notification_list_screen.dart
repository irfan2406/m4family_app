import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/data/models/notification_model.dart';
import 'package:m4_mobile/presentation/providers/notification_provider.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:intl/intl.dart';
import 'package:m4_mobile/presentation/widgets/main_shell.dart';
import 'package:m4_mobile/presentation/providers/cp_shell_provider.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/widgets/cp_bottom_nav.dart';
import 'package:m4_mobile/presentation/widgets/ios/ios_dialogs.dart';
import 'package:m4_mobile/presentation/widgets/min_tap_area.dart';
import 'package:m4_mobile/presentation/widgets/shell_back.dart';

/// Shared notifications screen — web parity with `(cp)/cp/notifications`,
/// `(user)/notifications`, `investor/notifications`. Card design is identical
/// across portals; only the subtitle ("Partner Updates" for CP vs "Stay
/// updated") and the sparkle icon are CP-specific. The partner portal's
/// accents are the theme green, like the other portals (they were gold).

/// The icon for a notification's type (web `getIcon(type)`): a tick for
/// success, a warning sign for alerts, % for offers, a bell otherwise.
/// Every icon is drawn in the brand [green] in all portals (they were gold,
/// which read as yellow).
({IconData icon, Color fg}) _iconFor(String? type, {required Color green}) {
  switch ((type ?? 'default').toLowerCase()) {
    case 'success':
      return (icon: LucideIcons.checkCircle, fg: green);
    case 'alert':
      return (icon: LucideIcons.alertTriangle, fg: green);
    case 'promotion':
      return (icon: LucideIcons.percent, fg: green);
    default:
      return (icon: LucideIcons.bell, fg: green);
  }
}

class NotificationListScreen extends ConsumerStatefulWidget {
  const NotificationListScreen({super.key});

  @override
  ConsumerState<NotificationListScreen> createState() =>
      _NotificationListScreenState();
}

class _NotificationListScreenState extends ConsumerState<NotificationListScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Refresh on open so the list + unread badge are current.
    Future.microtask(
      () => ref.read(notificationProvider.notifier).fetchNotifications(),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Refresh when the app returns to the foreground (web parity).
    if (state == AppLifecycleState.resumed) {
      ref.read(notificationProvider.notifier).fetchNotifications();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(notificationProvider);
    final scheme = Theme.of(context).colorScheme;
    final auth = ref.watch(authProvider);
    final role = (auth.user?['role'] ?? auth.role ?? '')
        .toString()
        .toLowerCase();
    final isCp = role == 'cp';
    // Partner accents: the theme green (they were gold).
    final green = scheme.primary;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      extendBody: true,
      // Web parity: persistent bottom nav. Shown for CP (the page is pushed
      // over the shell, so a tab tap pops back and selects that shell tab).
      bottomNavigationBar: isCp
          ? CpBottomNav(
              currentIndex: -1,
              onTap: (i) {
                ref.read(cpNavigationIndexProvider.notifier).state = i;
                if (Navigator.canPop(context)) Navigator.pop(context);
              },
            )
          : null,
      body: SafeArea(
        // Edge-to-edge: content runs under the gesture bar so scrolling fills
        // the screen. Trailing padding keeps the last item reachable.
        bottom: false,
        child: Column(
          children: [
            // Header
            Padding(
              // 12/12/8 + the back button's 48dp tap area (40 drawn): the
              // button and title stay where they were.
              padding: const EdgeInsets.fromLTRB(12, 12, 16, 8),
              child: Row(
                children: [
                  // Back button in a rounded card (web: rounded-xl glass).
                  MinTapArea(
                    label: 'Back',
                    onTap: () {
                      if (Navigator.canPop(context)) {
                        Navigator.pop(context);
                      } else if (!ShellBackScope.goBack(context)) {
                        // A tab: back to the page it was opened from.
                        final previousIndex = ref.read(
                          previousNavigationProvider,
                        );
                        ref.read(navigationProvider.notifier).state =
                            previousIndex;
                        try {
                          ref.read(cpNavigationIndexProvider.notifier).state =
                              previousIndex;
                        } catch (_) {}
                      }
                    },
                    child: Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: scheme.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: scheme.outlineVariant.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Icon(
                        LucideIcons.arrowLeft,
                        color: scheme.onSurface,
                        size: 18,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                'NOTIFICATIONS',
                                style: GoogleFonts.inter(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w500,
                                  color: scheme.onSurface,
                                  letterSpacing: 0.2,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isCp ? 'PARTNER UPDATES' : 'STAY UPDATED',
                          style: GoogleFonts.gelasio(
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurfaceVariant.withValues(
                              alpha: 0.7,
                            ),
                            letterSpacing: 2.5,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ).animate().fadeIn(duration: 600.ms).slideX(begin: -0.2),
                  ),
                  // "Mark all" pill — web parity: only when unread exist.
                  if (state.notifications.any((n) => n.read != true))
                    GestureDetector(
                      onTap: () => ref
                          .read(notificationProvider.notifier)
                          .markAllAsRead(),
                      child: Container(
                        height: 36,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: isCp
                              ? green.withValues(alpha: 0.08)
                              : scheme.surface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isCp
                                ? green.withValues(alpha: 0.3)
                                : scheme.outlineVariant.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              LucideIcons.checkCheck,
                              size: 14,
                              color: isCp ? green : scheme.onSurface,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'MARK ALL',
                              style: GoogleFonts.inter(
                                fontSize: 9,
                                fontWeight: FontWeight.w500,
                                color: isCp ? green : scheme.onSurface,
                                letterSpacing: 1,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Divider(
              height: 1,
              thickness: 1,
              color: scheme.outlineVariant.withValues(alpha: 0.35),
            ),

            // Notifications List
            Expanded(
              child: state.isLoading && state.notifications.isEmpty
                  ? Center(
                      child: CircularProgressIndicator.adaptive(
                        // Brand green in every portal (CP's was gold).
                        valueColor: AlwaysStoppedAnimation<Color>(
                          M4Theme.loaderGreen(context),
                        ),
                      ),
                    )
                  : state.notifications.isEmpty
                  ? _buildEmptyState(context)
                  : RefreshIndicator.adaptive(
                      onRefresh: () => ref
                          .read(notificationProvider.notifier)
                          .fetchNotifications(),
                      color: scheme.onSurface,
                      backgroundColor: scheme.surface,
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
                        itemCount: state.notifications.length,
                        separatorBuilder: (context, index) =>
                            const SizedBox(height: 16),
                        itemBuilder: (context, index) {
                          final notification = state.notifications[index];
                          return _NotificationItem(
                                notification: notification,
                                isCp: isCp,
                              )
                              .animate()
                              .fadeIn(delay: (index * 60).ms)
                              .slideY(begin: 0.1);
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            LucideIcons.bellOff,
            size: 64,
            color: scheme.onSurface.withValues(alpha: 0.15),
          ),
          const SizedBox(height: 24),
          Text(
            'NO NOTIFICATIONS',
            style: GoogleFonts.gelasio(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface.withValues(alpha: 0.68),
              letterSpacing: 2,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'We\'ll notify you when something important happens.',
            style: GoogleFonts.inter(
              fontSize: 10,
              color: scheme.onSurface.withValues(alpha: 0.68),
            ),
          ),
        ],
      ).animate().fadeIn(),
    );
  }
}

class _NotificationItem extends ConsumerWidget {
  final NotificationModel notification;
  final bool isCp;

  const _NotificationItem({required this.notification, required this.isCp});

  String _role(WidgetRef ref) =>
      (ref.read(authProvider).user?['role'] ??
              ref.read(authProvider).role ??
              '')
          .toString();

  /// Open the ticket chat a TICKET_REPLY points at, routed per portal.
  void _openTicketChat(BuildContext context, WidgetRef ref, String ticketId) {
    final role =
        (ref.read(authProvider).user?['role'] ??
                ref.read(authProvider).role ??
                '')
            .toString()
            .toLowerCase();
    final prefix = role == 'investor'
        ? '/investor/support/tickets'
        : role == 'cp'
        ? '/cp/support/tickets'
        : '/support/tickets';
    context.push('$prefix/$ticketId');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // The theme green in every portal (the partner's was gold).
    final accent = scheme.primary;

    // Web parity: date only — "Mar 14, 2026" uppercased (no time).
    final timeStr = DateFormat(
      'MMM d, y',
    ).format(notification.createdAt).toUpperCase();
    final bool isRead = notification.read == true;
    // Brand green: deep green on cream, the light green in dark mode (the
    // theme's primary is cream there).
    final ic = _iconFor(notification.type, green: M4Theme.loaderGreen(context));

    return GestureDetector(
      onTap: () {
        // An admin reply ("M4 Support replied") → mark read and jump straight
        // into the ticket chat. Everything else keeps the info dialog.
        if (notification.isTicketReply) {
          if (!notification.read) {
            ref.read(notificationProvider.notifier).markAsRead(notification.id);
          }
          _openTicketChat(context, ref, notification.ticketId!);
        } else if (notification.isReferralClosedItem &&
            NotificationModel.referralClosedLocation(_role(ref)) != null) {
          // "Your referral has booked" → the closed referrals.
          if (!notification.read) {
            ref.read(notificationProvider.notifier).markAsRead(notification.id);
          }
          context.push(NotificationModel.referralClosedLocation(_role(ref))!);
        } else if (notification.isPointsItem &&
            NotificationModel.pointsHistoryLocation(_role(ref)) != null) {
          // Points given, or a redemption approved / rejected → POINT HISTORY.
          if (!notification.read) {
            ref.read(notificationProvider.notifier).markAsRead(notification.id);
          }
          context.push(NotificationModel.pointsHistoryLocation(_role(ref))!);
        } else if (isCp &&
            NotificationModel.isCommissionType(notification.metaType)) {
          // The admin answered a commission request → that booking.
          if (!notification.read) {
            ref.read(notificationProvider.notifier).markAsRead(notification.id);
          }
          context.push(
            NotificationModel.commissionLocation(
              notification.metadata['bookingId'],
            ),
          );
        } else {
          // Opened = read: it shows as read from now on (it stayed unread).
          if (!notification.read) {
            ref.read(notificationProvider.notifier).markAsRead(notification.id);
          }
          _showNotificationDetail(context, notification, timeStr, ic);
        }
      },
      child: Container(
        decoration: BoxDecoration(
          // Web: unread → elevated white card + accent ring; read → faded.
          color: isDark
              ? scheme.surfaceContainerHighest.withValues(
                  alpha: isRead ? 0.12 : 0.3,
                )
              : Colors.white,
          // Web parity: rounded-[2.5rem] (40px).
          borderRadius: BorderRadius.circular(40),
          // Web parity (image 1): borderless white card — soft shadow only.
          border: isDark
              ? Border.all(color: Colors.white.withValues(alpha: 0.06))
              : null,
          boxShadow: isDark
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 30,
                    offset: const Offset(0, 14),
                  ),
                ],
        ),
        child: Opacity(
          opacity: isRead ? 0.6 : 1,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Type icon (web: w-12 h-12 rounded-2xl, tinted by type).
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: ic.fg.withValues(alpha: isDark ? 0.2 : 0.1),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(ic.icon, size: 24, color: ic.fg),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              notification.title.toString().toUpperCase(),
                              style: GoogleFonts.inter(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: isRead
                                    ? scheme.onSurfaceVariant
                                    : scheme.onSurface,
                                letterSpacing: 0.2,
                              ),
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              timeStr,
                              style: GoogleFonts.inter(
                                fontSize: 8,
                                color: scheme.onSurfaceVariant.withValues(
                                  alpha: 0.7,
                                ),
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                          if (!isRead) ...[
                            const SizedBox(width: 8),
                            Container(
                              margin: const EdgeInsets.only(top: 4),
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: accent,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        notification.message.toString(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                          height: 1.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showNotificationDetail(
    BuildContext context,
    dynamic notification,
    String timeStr,
    ({IconData icon, Color fg}) ic,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // The theme green in every portal (the partner's was gold).
    final accent = scheme.primary;

    showM4Dialog(
      context: context,
      barrierDismissible: true,
      builder: (context) => Material(
        color: Colors.transparent,
        child: Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 32),
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF141B3A) : const Color(0xFFF4EFE3),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.2),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.4),
                  blurRadius: 40,
                  spreadRadius: 10,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Align(
                  alignment: Alignment.topRight,
                  child: IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(
                      LucideIcons.x,
                      size: 18,
                      color: scheme.onSurface.withValues(alpha: 0.4),
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                ),
                Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: ic.fg.withValues(alpha: isDark ? 0.2 : 0.1),
                    // Web parity: rounded-[2.5rem] on 80px = circular.
                    shape: BoxShape.circle,
                  ),
                  child: Icon(ic.icon, size: 36, color: ic.fg),
                ),
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Text(
                        (notification.type ?? 'UPDATE')
                            .toString()
                            .toUpperCase(),
                        style: GoogleFonts.inter(
                          fontSize: 8,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1,
                          color: accent,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '• $timeStr',
                        style: GoogleFonts.inter(
                          fontSize: 8,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1,
                          color: scheme.onSurface.withValues(alpha: 0.68),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  notification.title.toString(),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.gelasio(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 24),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: scheme.onSurface.withValues(alpha: 0.02),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: scheme.outlineVariant.withValues(alpha: 0.1),
                    ),
                  ),
                  child: Text(
                    notification.message.toString(),
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface.withValues(alpha: 0.8),
                      height: 1.6,
                    ),
                  ),
                ),
                const SizedBox(height: 32),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(context),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: scheme.onSurface,
                      foregroundColor: scheme.surface,
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      elevation: 0,
                    ),
                    child: Text(
                      'DONE',
                      style: GoogleFonts.gelasio(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 2,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
