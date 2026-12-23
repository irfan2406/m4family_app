import 'package:m4_mobile/presentation/widgets/drawer_glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/widgets/notification_badge.dart';
import 'package:m4_mobile/presentation/providers/custom_views_provider.dart';
import 'package:m4_mobile/presentation/providers/investor_shell_provider.dart';
import 'package:m4_mobile/core/utils/support_handlers.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_relations_screen.dart';
import 'package:m4_mobile/presentation/widgets/ios/ios_dialogs.dart';
import 'package:m4_mobile/presentation/widgets/menu_navigation.dart';

/// Investor drawer — mirrors [CpSidebarMenu] with gold accent and investor menu items.
/// Home/Projects/Support switch shell tabs; the rest route via `context.push`.
class InvestorSidebarMenu extends ConsumerStatefulWidget {
  const InvestorSidebarMenu({super.key});

  @override
  ConsumerState<InvestorSidebarMenu> createState() =>
      _InvestorSidebarMenuState();
}

class _InvestorSidebarMenuState extends ConsumerState<InvestorSidebarMenu> {
  bool _isContentOpen = false;
  bool _isCustomViewsOpen = false;

  void _close() => Navigator.of(context).pop();

  void _setTab(int i) {
    ref.read(investorNavigationIndexProvider.notifier).state = i;
    // Also closes a page the menu was opened on (Communities, Media…), or
    // the tab would change out of sight under it.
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
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.black.withValues(alpha: 0.06),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: const Color(0xFFC65B46).withValues(alpha: 0.12),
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
                              ? Colors.white.withValues(alpha: 0.06)
                              : Colors.white.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.08)
                                : Colors.black.withValues(alpha: 0.06),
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
    final idx = ref.watch(investorNavigationIndexProvider);

    return Drawer(
      width: M4Drawer.panelWidth(context),
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: DecoratedBox(
        // Large soft ambient lift — the luxury floating-card effect, no hard
        // shadow and no harsh outline.
        decoration: BoxDecoration(
          boxShadow: M4Drawer.shadow,
          border: Border(right: BorderSide(color: M4Drawer.border)),
        ),
        child: Stack(
          children: [
            // Frosted deep-green glass with the cream and blue blooms.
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
                          'INVESTOR MENU',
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
                        // Web parity: the investor menu mirrors the web nav —
                        // Home, Communities, Properties, Content Hub (dropdown),
                        // Custom Views (dropdown), Notifications, Who we are,
                        // Contact Us, Careers.
                        _SidebarItem(
                          icon: LucideIcons.home,
                          label: 'Home',
                          isActive: idx == 0,
                          onTap: () => _setTab(0),
                        ),
                        _SidebarItem(
                          icon: LucideIcons.building2,
                          label: 'Communities',
                          isActive: false,
                          onTap: () => _go('/investor/communities'),
                        ),
                        _SidebarItem(
                          icon: LucideIcons.compass,
                          label: 'Properties',
                          isActive: idx == 1,
                          onTap: () => _setTab(1),
                        ),
                        _SidebarDropdown(
                          icon: LucideIcons.bell,
                          label: 'Content Hub',
                          isOpen: _isContentOpen,
                          onToggle: () =>
                              setState(() => _isContentOpen = !_isContentOpen),
                          subItems: [
                            _SidebarSubItem(
                              icon: LucideIcons.playCircle,
                              label: 'Media',
                              onTap: () => _go('/investor/media'),
                            ),
                            _SidebarSubItem(
                              icon: LucideIcons.zap,
                              label: 'Highlights',
                              onTap: () => _go('/investor/highlights'),
                            ),
                            _SidebarSubItem(
                              icon: LucideIcons.calendar,
                              label: 'Events',
                              onTap: () => _go('/investor/events'),
                            ),
                            _SidebarSubItem(
                              icon: LucideIcons.fileText,
                              label: 'Blog',
                              onTap: () => _go('/investor/blog'),
                            ),
                          ],
                        ),
                        _SidebarDropdown(
                          icon: LucideIcons.sparkles,
                          label: 'Custom Views',
                          isOpen: _isCustomViewsOpen,
                          onToggle: () => setState(
                            () => _isCustomViewsOpen = !_isCustomViewsOpen,
                          ),
                          subItems: [
                            // Hidden when Custom Views is off for investors; the
                            // My Custom Views history stays available.
                            if (!ref.watch(customViewsClosedProvider))
                              _SidebarSubItem(
                                icon: LucideIcons.sparkles,
                                label: 'Custom Views',
                                onTap: () => _go('/investor/custom-views'),
                              ),
                            _SidebarSubItem(
                              icon: LucideIcons.star,
                              label: 'My Custom Views',
                              onTap: () => _go('/investor/my-custom-views'),
                            ),
                          ],
                        ),
                        _SidebarItem(
                          icon: LucideIcons.bell,
                          label: 'Notifications',
                          isActive: false,
                          onTap: () => _go('/investor/notifications'),
                          trailing: const NotificationBadge(),
                        ),
                        _SidebarItem(
                          icon: LucideIcons.info,
                          label: 'Who we are',
                          isActive: false,
                          onTap: () => _go('/investor/about'),
                        ),
                        _SidebarItem(
                          icon: LucideIcons.headphones,
                          label: 'Contact Us',
                          isActive: false,
                          onTap: () => _go('/investor/contact'),
                        ),
                        _SidebarItem(
                          icon: LucideIcons.briefcase,
                          label: 'Careers',
                          isActive: false,
                          onTap: () => _go('/investor/careers'),
                        ),
                        _SidebarItem(
                          icon: LucideIcons.trendingUp,
                          label: 'Investor Relations',
                          isActive: false,
                          onTap: () {
                            _close();
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const InvestorRelationsScreen(),
                              ),
                            );
                          },
                        ),

                        // Quick Actions (web parity)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 24, 8, 8),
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
                          onTap: () {
                            ref
                                    .read(
                                      investorNavigationIndexProvider.notifier,
                                    )
                                    .state =
                                0;
                            ref
                                .read(
                                  investorInquiryScrollTriggerProvider.notifier,
                                )
                                .state++;
                            closeMenuAndPagesAbove(context);
                          },
                        ),
                        const _SidebarItem(
                          icon: LucideIcons.phone,
                          label: 'Call',
                          isActive: false,
                          onTap: SupportHandlers.launchCall,
                        ),
                        const _SidebarItem(
                          icon: LucideIcons.messageSquare,
                          label: 'Whatsapp',
                          isActive: false,
                          onTap: SupportHandlers.launchWhatsApp,
                        ),
                        _SidebarItem(
                          icon: LucideIcons.users,
                          label: 'Referral',
                          isActive: false,
                          onTap: () => _go('/investor/referral'),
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
                          color: const Color(
                            0xFFC65B46,
                          ).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.05),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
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

/// Expandable menu group (Content Hub / Custom Views) — a header row with a
/// chevron that reveals its sub-items.
class _SidebarDropdown extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isOpen;
  final VoidCallback onToggle;
  final List<Widget> subItems;

  const _SidebarDropdown({
    required this.icon,
    required this.label,
    required this.isOpen,
    required this.onToggle,
    required this.subItems,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _SidebarItem(
          icon: icon,
          label: label,
          isActive: false,
          onTap: onToggle,
          trailing: Icon(
            isOpen ? LucideIcons.chevronUp : LucideIcons.chevronDown,
            color: Colors.white,
            size: 16,
          ),
        ),
        if (isOpen)
          Padding(
            padding: const EdgeInsets.only(left: 56, right: 8),
            child: Column(children: subItems),
          ),
      ],
    );
  }
}

class _SidebarSubItem extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  const _SidebarSubItem({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : const Color(0xFFF4EFE3);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: (isDark ? Colors.white : const Color(0xFFF4EFE3))
                    .withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Center(child: Icon(icon, size: 15, color: Colors.white)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: fg.withValues(alpha: 0.85),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
