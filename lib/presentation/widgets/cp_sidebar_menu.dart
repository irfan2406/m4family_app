import 'package:m4_mobile/presentation/widgets/drawer_glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/utils/support_handlers.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/widgets/notification_badge.dart';
import 'package:m4_mobile/presentation/providers/custom_views_provider.dart';
import 'package:m4_mobile/presentation/providers/cp_shell_provider.dart';
import 'package:m4_mobile/presentation/widgets/ios/ios_dialogs.dart';
import 'package:m4_mobile/presentation/widgets/menu_navigation.dart';

class CpSidebarMenu extends ConsumerStatefulWidget {
  const CpSidebarMenu({super.key});

  @override
  ConsumerState<CpSidebarMenu> createState() => _CpSidebarMenuState();
}

class _CpSidebarMenuState extends ConsumerState<CpSidebarMenu> {
  void _close() => Navigator.of(context).pop();

  void _setTab(int i) {
    ref.read(cpNavigationIndexProvider.notifier).state = i;
    // Also closes a page the menu was opened on (Blog, Bookings…), or the
    // tab would change out of sight under it.
    closeMenuAndPagesAbove(context);
  }

  void _go(String path) {
    _close();
    context.push(path);
  }

  // Confirm before logging out — a Yes/No popup so a stray tap can't log out.
  Future<void> _confirmLogout() async {
    // Dark mode is gone, so this is always false. It is NOT read from the
    // ambient brightness: the drawer can be opened from a green "showcase"
    // screen, whose theme reports Brightness.dark, and that would flip the
    // menu to tones it never used in light mode.
    const bool isDark = false;
    final confirmed = await showM4Dialog<bool>(
      context: context,
      barrierDismissible: true,
      // The Android dialog is always cream (see isDark above), so is this.
      iosAlert: (dialogCtx) => M4IosAlert(
        title: 'Logout',
        message: 'Are you sure you want to logout?',
        brightness: Brightness.light,
        actions: [
          M4IosAlertAction(
            'NO',
            isDefault: true,
            onPressed: () => Navigator.of(dialogCtx).pop(false),
          ),
          M4IosAlertAction(
            'YES',
            isDestructive: true,
            onPressed: () => Navigator.of(dialogCtx).pop(true),
          ),
        ],
      ),
      builder: (dialogCtx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 40),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF141B3A) : const Color(0xFFF4EFE3),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isDark
                  ? Colors.white.withOpacity(0.08)
                  : Colors.black.withOpacity(0.06),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: const Color(0xFFC65B46).withOpacity(0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  LucideIcons.logOut,
                  color: const Color(0xFFC65B46),
                  size: 24,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Logout',
                style: GoogleFonts.gelasio(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: isDark ? Colors.white : const Color(0xFF0C312B),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Are you sure you want to logout?',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: isDark
                      ? Colors.white60
                      : const Color(0xFF0C312B).withValues(alpha: 0.78),
                ),
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => Navigator.of(dialogCtx).pop(false),
                      child: Container(
                        height: 48,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withOpacity(0.06)
                              : Colors.white.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isDark
                                ? Colors.white.withOpacity(0.08)
                                : Colors.black.withOpacity(0.06),
                          ),
                        ),
                        child: Text(
                          'NO',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            letterSpacing: 1.2,
                            color: isDark ? Colors.white70 : Colors.grey[800],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: GestureDetector(
                      onTap: () => Navigator.of(dialogCtx).pop(true),
                      child: Container(
                        height: 48,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: const Color(0xFFC65B46),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          'YES',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            letterSpacing: 1.2,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (confirmed != true) return;
    _close();
    await ref.read(authProvider.notifier).logout();
    if (!mounted) return;
    // After logout, go to guest mode, not the login screen.
    context.go('/home');
  }

  @override
  Widget build(BuildContext context) {
    final idx = ref.watch(cpNavigationIndexProvider);

    return Drawer(
      width: M4Drawer.panelWidth(context),
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: DecoratedBox(
        // Large soft ambient lift and an almost-invisible cream hairline —
        // the luxury floating-card effect, no hard shadow or harsh outline.
        decoration: BoxDecoration(
          boxShadow: M4Drawer.shadow,
          border: Border(right: BorderSide(color: M4Drawer.border)),
        ),
        child: Stack(
          children: [
            // Figma glass panel: deep-green base, cream bloom through
            // the middle, blue bloom low down, #0B0000 10% veil, blur 40.
            const DrawerGlass(),
            SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
                    child: Row(
                      children: [
                        Text(
                          'PARTNER MENU',
                          style: GoogleFonts.gelasio(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 2,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Main Menu
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      children: [
                        // Web parity (CPSidebar.tsx menuItems order): Home
                        // (the web's "Dashboard", called Home like in every
                        // other portal), Profile, Notifications, Properties,
                        // Custom Views, Content Hub, Communities, Bookings,
                        // Support Hub.
                        _SidebarItem(
                          icon: LucideIcons.home,
                          label: 'Home',
                          isActive: idx == 0,
                          onTap: () => _setTab(0),
                        ),
                        _SidebarItem(
                          icon: LucideIcons.users,
                          label: 'Profile',
                          isActive: idx == 4,
                          onTap: () => _setTab(4),
                        ),
                        _SidebarItem(
                          icon: LucideIcons.bell,
                          label: 'Notifications',
                          isActive: false,
                          onTap: () => _go('/notifications'),
                          trailing: const NotificationBadge(),
                        ),
                        _SidebarItem(
                          icon: LucideIcons.compass,
                          label: 'Properties',
                          isActive: idx == 2,
                          onTap: () => _setTab(2),
                        ),
                        // Hidden when Admin Panel switches Custom Views off for
                        // partner accounts.
                        if (!ref.watch(customViewsClosedProvider))
                          _SidebarItem(
                            icon: LucideIcons.sparkles,
                            label: 'Custom Views',
                            isActive: false,
                            onTap: () => _go('/cp/custom-views'),
                          ),

                        Theme(
                          data: Theme.of(
                            context,
                          ).copyWith(dividerColor: Colors.transparent),
                          child: ExpansionTile(
                            iconColor: const Color(0xFFF4EFE3),
                            collapsedIconColor: const Color(0xFFF4EFE3),
                            onExpansionChanged: (_) {},
                            tilePadding: EdgeInsets.zero,
                            title: const _SidebarItem(
                              icon: LucideIcons.sparkles,
                              label: 'Content Hub',
                              isActive: false,
                            ),
                            // Web parity: sub-items navigate to their own routes
                            // (/cp/media, /cp/highlights, /cp/events, /cp/blog) —
                            // there is no Content Hub tab in the CP shell, so the
                            // old setTab(9) crashed (index out of range).
                            children: [
                              _SubItem(
                                label: 'Media',
                                onTap: () => _go('/cp/media'),
                              ),
                              _SubItem(
                                label: 'Highlights',
                                onTap: () => _go('/cp/highlights'),
                              ),
                              _SubItem(
                                label: 'Events',
                                onTap: () => _go('/cp/events'),
                              ),
                              _SubItem(
                                label: 'Blog',
                                onTap: () => _go('/cp/blog'),
                              ),
                            ],
                          ),
                        ),

                        _SidebarItem(
                          icon: LucideIcons.building2,
                          label: 'Communities',
                          isActive: false,
                          onTap: () => _go('/communities'),
                        ),
                        _SidebarItem(
                          icon: LucideIcons.calendar,
                          label: 'Bookings',
                          isActive: false,
                          onTap: () => _go('/cp/booking/my-bookings'),
                        ),
                        // The referral page (refer a client, wallet, history)
                        // had no entry anywhere in the CP app — it was only
                        // linked from the unreachable Partner Hub.
                        _SidebarItem(
                          icon: LucideIcons.users,
                          label: 'Referrals',
                          isActive: false,
                          onTap: () => _go('/cp/referral'),
                        ),
                        _SidebarItem(
                          icon: LucideIcons.headphones,
                          label: 'Support Hub',
                          isActive: idx == 3,
                          onTap: () => _setTab(3),
                        ),

                        const SizedBox(height: 24),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          child: Text(
                            'QUICK ACTIONS',
                            style: GoogleFonts.gelasio(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 2,
                              color: Colors.white,
                            ),
                          ),
                        ),

                        _SidebarItem(
                          icon: LucideIcons.mail,
                          label: 'Enquiry',
                          isActive: false,
                          // Opens the "Register Interest" form (same fields and
                          // design as the web home #interest-form section).
                          onTap: () => _go('/cp/booking/inquiry'),
                        ),
                        _SidebarItem(
                          icon: LucideIcons.phone,
                          label: 'Call',
                          isActive: false,
                          onTap: () {
                            _close();
                            SupportHandlers.launchCall();
                          },
                        ),
                        _SidebarItem(
                          icon: LucideIcons.messageSquare,
                          label: 'Whatsapp',
                          isActive: false,
                          onTap: () {
                            _close();
                            SupportHandlers.launchWhatsApp();
                          },
                        ),
                      ],
                    ),
                  ),

                  // Logout
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: GestureDetector(
                      onTap: _confirmLogout,
                      child: Container(
                        height: 56,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          // Same treatment as the guest drawer's exit button:
                          // a coral tint with a coral hairline, not a solid
                          // cream pill.
                          color: const Color(0xFFC65B46).withOpacity(0.12),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: const Color(0xFFC65B46).withOpacity(0.1),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              LucideIcons.logOut,
                              size: 18,
                              color: const Color(0xFFC65B46),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              'LOGOUT',
                              style: GoogleFonts.gelasio(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.5,
                                color: const Color(0xFFC65B46),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isActive;
  final VoidCallback? onTap;
  final Widget? trailing;

  const _SidebarItem({
    required this.icon,
    required this.label,
    required this.isActive,
    this.onTap,
    this.trailing,
  });

  // Rendering is M4DrawerTile — the one row every portal uses.
  @override
  Widget build(BuildContext context) => M4DrawerTile(
    icon: icon,
    label: label,
    isActive: isActive,
    onTap: onTap,
    trailing: trailing,
  );
}

class _SubItem extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _SubItem({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(60, 10, 24, 10),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: (isDark ? Colors.white : const Color(0xFFF4EFE3))
                    .withOpacity(0.05),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                LucideIcons.logIn,
                size: 14,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: isDark ? Colors.white : const Color(0xFFF4EFE3),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
