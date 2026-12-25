import 'package:cached_network_image/cached_network_image.dart';
import 'package:m4_mobile/core/utils/image_variants.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/rewards_wallet_provider.dart';
import 'package:m4_mobile/presentation/providers/investor_shell_provider.dart';
import 'package:m4_mobile/presentation/widgets/ios/ios_dialogs.dart';
import 'package:m4_mobile/presentation/widgets/nav_auto_hide.dart';
import 'package:m4_mobile/presentation/widgets/shell_back.dart';

/// Investor profile — parity with web `app/investor/profile/page.tsx`
/// (profile card, points, property services, referral, logout). Follows M4 conventions.
class InvestorProfileScreen extends ConsumerStatefulWidget {
  const InvestorProfileScreen({super.key});

  @override
  ConsumerState<InvestorProfileScreen> createState() =>
      _InvestorProfileScreenState();
}

class _InvestorProfileScreenState extends ConsumerState<InvestorProfileScreen> {
  bool _loading = true;
  Map<String, dynamic>? _me;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _fetchUser());
  }

  Future<void> _fetchUser() async {
    setState(() => _loading = true);
    try {
      final res = await ref.read(apiClientProvider).getCurrentUser();
      final body = res.data;
      if (body is Map && body['status'] == true && body['data'] is Map) {
        setState(() => _me = Map<String, dynamic>.from(body['data'] as Map));
      } else if (body is Map && body['data'] is Map) {
        setState(() => _me = Map<String, dynamic>.from(body['data'] as Map));
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Map<String, dynamic> _user() {
    if (_me != null) return _me!;
    final u = ref.read(authProvider).user;
    if (u != null) return Map<String, dynamic>.from(u);
    return {};
  }

  String _name(Map<String, dynamic> u) {
    final fn = u['fullName']?.toString().trim();
    if (fn != null && fn.isNotEmpty) return fn;
    final combined = '${u['firstName'] ?? ''} ${u['lastName'] ?? ''}'.trim();
    if (combined.isNotEmpty) return combined;
    return u['phone']?.toString() ?? 'Member';
  }

  String _avatarUrl(Map<String, dynamic> u) {
    final raw = u['avatar'] ?? u['avatarUrl'];
    final resolved = ref.read(apiClientProvider).resolveUrl(raw?.toString());
    if (resolved.isNotEmpty) return resolved;
    return 'https://ui-avatars.com/api/?name=${Uri.encodeComponent(_name(u))}&background=random';
  }

  String? _born(Map<String, dynamic> u) {
    final raw = u['dob'];
    if (raw == null || raw.toString().isEmpty) return null;
    try {
      return DateFormat('d MMM y').format(DateTime.parse(raw.toString()));
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? Colors.black : const Color(0xFFD4CFBC);
    final textPrimary = isDark
        ? const Color(0xFFF4EFE3)
        : const Color(0xFF0C312B);
    final muted = textPrimary.withValues(alpha: 0.5);

    if (_loading) {
      return Scaffold(
        backgroundColor: bg,
        body: Center(
          child: CircularProgressIndicator.adaptive(
            valueColor: AlwaysStoppedAnimation<Color>(
              M4Theme.loaderGreen(context),
            ),
          ),
        ),
      );
    }

    final u = _user();
    final name = _name(u);
    final email = u['email']?.toString() ?? 'no email provided';
    final phone = u['phone']?.toString().isNotEmpty == true
        ? u['phone'].toString()
        : 'Not provided';
    final address = u['address']?.toString().isNotEmpty == true
        ? u['address'].toString()
        : 'No address provided';
    // POINTS = the reward wallet's availablePoints (backend, 24 Dec 2026),
    // not loyaltyPoints: a separate number that cannot be redeemed.
    final points =
        ref.watch(rewardsWalletPointsProvider).valueOrNull?.toString() ?? '—';
    final born = _born(u);

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        // Edge-to-edge: content runs under the gesture bar so scrolling fills
        // the screen. Trailing padding keeps the last item reachable.
        bottom: false,
        child: SingleChildScrollView(
          // Clears the floating bar on every phone (a fixed 96 left LOG OUT
          // under it on phones with a taller button area).
          padding: EdgeInsets.fromLTRB(24, 8, 24, navBarClearance(context)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Material(
                    color: textPrimary.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      onTap: () {
                        // A tab: back to the page it was opened from.
                        if (!ShellBackScope.goBack(context)) {
                          ref
                                  .read(
                                    investorNavigationIndexProvider.notifier,
                                  )
                                  .state =
                              0;
                        }
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: textPrimary.withValues(alpha: 0.08),
                          ),
                        ),
                        child: Icon(
                          LucideIcons.arrowLeft,
                          size: 20,
                          color: textPrimary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'MY PROFILE',
                        style: GoogleFonts.gelasio(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: textPrimary,
                          letterSpacing: -0.5,
                        ),
                      ),
                    ),
                  ),
                  Material(
                    color: textPrimary.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      onTap: () => context.push('/investor/settings'),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: textPrimary.withValues(alpha: 0.08),
                          ),
                        ),
                        child: Icon(
                          LucideIcons.settings,
                          size: 20,
                          color: muted,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              GestureDetector(
                onTap: () async {
                  await context.push('/investor/profile/details');
                  if (mounted) _fetchUser();
                },
                child: _profileCard(
                  isDark,
                  textPrimary,
                  muted,
                  bg,
                  name: name,
                  email: email,
                  phone: phone,
                  address: address,
                  born: born,
                  points: points,
                  hasPhoto:
                      (u['avatar'] ?? u['avatarUrl'])
                          ?.toString()
                          .trim()
                          .isNotEmpty ==
                      true,
                  avatarUrl: _avatarUrl(u),
                ),
              ),
              const SizedBox(height: 28),
              _sectionLabel('FAMILY', muted),
              const SizedBox(height: 12),
              _linkRow(
                textPrimary,
                muted,
                isDark,
                title: 'My Family',
                subtitle: 'Manage your family details',
                icon: LucideIcons.users,
                onTap: () => context.push('/investor/profile/family'),
              ),
              const SizedBox(height: 24),
              _sectionLabel('PROPERTY SERVICES', muted),
              const SizedBox(height: 12),
              _linkRow(
                textPrimary,
                muted,
                isDark,
                title: 'My Properties',
                subtitle: 'View your purchased units & documents',
                icon: LucideIcons.building2,
                onTap: () => context.push('/investor/portfolio'),
              ),
              const SizedBox(height: 24),
              _sectionLabel('MANAGEMENT & SUPPORT', muted),
              const SizedBox(height: 12),
              _linkRow(
                textPrimary,
                muted,
                isDark,
                title: 'My Custom Views',
                subtitle: 'Personalise your purchased units',
                icon: LucideIcons.palette,
                onTap: () => context.push('/investor/my-custom-views'),
              ),
              const SizedBox(height: 10),
              _linkRow(
                textPrimary,
                muted,
                isDark,
                title: 'M4 Referral Program',
                subtitle: 'Share & Earn rewards',
                icon: LucideIcons.users,
                onTap: () => context.push('/investor/referral'),
              ),
              const SizedBox(height: 28),
              _logoutButton(context),
            ],
          ),
        ),
      ),
    );
  }

  // Web parity: first two initials (or first letter of first two words).
  String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'M';
    if (parts.length == 1) {
      final p = parts.first;
      return (p.length >= 2 ? p.substring(0, 2) : p).toUpperCase();
    }
    return (parts[0][0] + parts[1][0]).toUpperCase();
  }

  Widget _profileCard(
    bool isDark,
    Color textPrimary,
    Color muted,
    Color bg, {
    required String name,
    required String email,
    required String phone,
    required String address,
    required String? born,
    required dynamic points,
    required bool hasPhoto,
    required String avatarUrl,
  }) {
    // Deeper cream (lightAccent) so the card reads as cream against the greige
    // page instead of near-white.
    final card = isDark
        ? const Color(0xFFF4EFE3).withValues(alpha: 0.03)
        : const Color(0xFFEDE5D6);
    final border = (isDark ? const Color(0xFFF4EFE3) : const Color(0xFF0C312B))
        .withValues(alpha: isDark ? 0.08 : 0.06);
    // Web parity: initials on a lime accent square (no photo/gold border).
    final initials = _initials(name);
    final Widget avatarChild = Center(
      child: Text(
        initials,
        style: GoogleFonts.gelasio(
          fontSize: 28,
          fontWeight: FontWeight.w700,
          color: const Color(0xFF0C312B),
        ),
      ),
    );
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
        color: card,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.06),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(24),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 80,
                  height: 80,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    color: const Color(
                      0xFFF4EFE3,
                    ), // lighter cream tile on the deeper cream card
                  ),
                  child: hasPhoto
                      ? CachedNetworkImage(
                          fadeInDuration: Duration.zero,
                          fadeOutDuration: Duration.zero,
                          // The avatar's small copy (image_variants.dart).
                          imageUrl: sizedImageUrl(avatarUrl, ImageSize.thumb),
                          fit: BoxFit.cover,
                          memCacheWidth: 160,
                          errorWidget: (_, __, ___) => avatarChild,
                        )
                      : avatarChild,
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name.toUpperCase(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: textPrimary,
                          letterSpacing: 0.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: muted,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        phone,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: textPrimary,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: textPrimary,
                          borderRadius: BorderRadius.circular(100),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(LucideIcons.mapPin, size: 12, color: bg),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                address.toUpperCase(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: bg,
                                  letterSpacing: 1,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (born != null) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(LucideIcons.calendar, size: 12, color: muted),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'BORN: $born',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: textPrimary.withValues(alpha: 0.7),
                                  letterSpacing: 0.8,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: border)),
              color: textPrimary.withValues(alpha: 0.02),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'POINTS',
                  style: GoogleFonts.gelasio(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: textPrimary,
                    letterSpacing: 2,
                  ),
                ),
                Text(
                  '$points',
                  style: GoogleFonts.gelasio(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: textPrimary,
                    letterSpacing: -0.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionLabel(String text, Color muted) {
    return Text(
      text,
      style: GoogleFonts.gelasio(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: muted,
        letterSpacing: 2.5,
      ),
    );
  }

  Widget _linkRow(
    Color textPrimary,
    Color muted,
    bool isDark, {
    required String title,
    required String subtitle,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    final border = (isDark ? const Color(0xFFF4EFE3) : const Color(0xFF0C312B))
        .withValues(alpha: isDark ? 0.08 : 0.06);
    return Material(
      color: textPrimary.withValues(alpha: 0.03),
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: border),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: textPrimary.withValues(alpha: 0.05),
                  border: Border.all(
                    color: textPrimary.withValues(alpha: 0.06),
                  ),
                ),
                child: Icon(icon, size: 20, color: textPrimary),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle.toUpperCase(),
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                        color: muted,
                        letterSpacing: 1,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(LucideIcons.chevronRight, size: 18, color: muted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _logoutButton(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () async {
          final go = await showM4Dialog<bool>(
            context: context,
            iosAlert: (ctx) => M4IosAlert(
              title: 'Log out',
              message: 'Sign out of your investor account?',
              actions: [
                M4IosAlertAction(
                  'Cancel',
                  isDefault: true,
                  onPressed: () => Navigator.pop(ctx, false),
                ),
                M4IosAlertAction(
                  'Log out',
                  isDestructive: true,
                  onPressed: () => Navigator.pop(ctx, true),
                ),
              ],
            ),
            builder: (ctx) => AlertDialog(
              title: Text(
                'Log out',
                style: GoogleFonts.inter(fontWeight: FontWeight.w700),
              ),
              content: const Text('Sign out of your investor account?'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text(
                    'Log out',
                    style: TextStyle(color: Colors.red),
                  ),
                ),
              ],
            ),
          );
          if (go == true && context.mounted) {
            await ref.read(authProvider.notifier).logout();
            if (!context.mounted) return;
            // After logout, go to guest mode, not the login page.
            context.go('/home');
          }
        },
        borderRadius: BorderRadius.circular(28),
        child: Container(
          height: 56,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: Colors.red.withValues(alpha: 0.35)),
            color: Colors.red.withValues(alpha: 0.08),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(LucideIcons.logOut, size: 18, color: Colors.red),
              const SizedBox(width: 8),
              Text(
                'LOG OUT',
                style: GoogleFonts.gelasio(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: Colors.red,
                  letterSpacing: 2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
