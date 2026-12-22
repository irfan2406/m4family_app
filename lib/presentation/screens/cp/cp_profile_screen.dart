import 'package:cached_network_image/cached_network_image.dart';
import 'package:m4_mobile/core/utils/image_variants.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/widgets/ios/ios_dialogs.dart';
import 'package:m4_mobile/presentation/widgets/nav_auto_hide.dart';

/// CP profile — parity with web `app/(cp)/cp/profile/page.tsx`. The web page
/// only links out to `/cp/profile/employees` for team management (handled by
/// the dedicated CpEmployeesScreen) rather than inlining a payment tracker,
/// employee list, or extra link rows — this screen mirrors that exactly.
class CpProfileScreen extends ConsumerStatefulWidget {
  const CpProfileScreen({super.key});

  @override
  ConsumerState<CpProfileScreen> createState() => _CpProfileScreenState();
}

class _CpProfileScreenState extends ConsumerState<CpProfileScreen> {
  bool _loading = true;
  Map<String, dynamic>? _me;

  /// The partner's team (GET /api/cp/employees), shown on the profile.
  /// Null until loaded (or when it could not be).
  List<dynamic>? _employees;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fetchUser();
    });
  }

  Future<void> _fetchUser() async {
    setState(() => _loading = true);
    try {
      final api = ref.read(apiClientProvider);
      final res = await api.getCurrentUser();
      final body = res.data;
      if (body is Map && body['status'] == true && body['data'] is Map) {
        setState(() => _me = Map<String, dynamic>.from(body['data'] as Map));
      }
    } catch (e) {
      debugPrint('CP profile /auth/me: $e');
    }
    if (mounted) setState(() => _loading = false);
    _fetchEmployees();
  }

  Future<void> _fetchEmployees() async {
    try {
      final res = await ref.read(apiClientProvider).getCpEmployees();
      final body = res.data;
      if (body is Map && body['status'] == true && body['data'] is List) {
        if (mounted) {
          setState(() => _employees = List<dynamic>.from(body['data']));
        }
      }
    } catch (e) {
      debugPrint('CP profile /cp/employees: $e');
    }
  }

  Map<String, dynamic> _effectiveUser() {
    // `watch`, not `read`: saving a new name updates the session, and this
    // header has to repaint for the change to show. It also merges instead of
    // preferring `_me` outright - `_me` is a snapshot taken when the screen
    // opened, so on its own it kept serving the pre-save name.
    final auth = ref.watch(authProvider).user;
    final base = _me == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(_me!);
    if (auth == null) return base;
    return {...base, ...Map<String, dynamic>.from(auth)};
  }

  String _name(Map<String, dynamic> u) {
    final fn = u['fullName']?.toString().trim();
    if (fn != null && fn.isNotEmpty) return fn;
    final first = u['firstName']?.toString() ?? '';
    final last = u['lastName']?.toString() ?? '';
    final combined = '$first $last'.trim();
    if (combined.isNotEmpty) return combined;
    final company = u['companyName']?.toString().trim();
    if (company != null && company.isNotEmpty) return company;
    return 'Partner';
  }

  /// The firm's logo — the partner account's uploaded picture (`avatar` /
  /// `avatarUrl`, the same field the website's partner profile shows). Empty
  /// when none is uploaded: the card then shows the firm's initials, never a
  /// stock photo of a stranger.
  String _avatarUrl(Map<String, dynamic> u) {
    final raw = u['avatar'] ?? u['avatarUrl'];
    if (raw == null || raw.toString().trim().isEmpty) return '';
    return ref.read(apiClientProvider).resolveUrl(raw.toString());
  }

  /// "3 employees · Rahul, Priya, Amit +1" — or "No employees added yet".
  static String _teamSummary(List<dynamic> employees) {
    final names = [
      for (final e in employees)
        if (e is Map && (e['name'] ?? '').toString().trim().isNotEmpty)
          (e['name'] as Object).toString().trim(),
    ];
    final n = employees.length;
    if (n == 0) return 'No employees added yet';
    final count = '$n employee${n == 1 ? '' : 's'}';
    if (names.isEmpty) return count;
    final shown = names.take(3).join(', ');
    final more = names.length > 3 ? ' +${names.length - 3}' : '';
    return '$count · $shown$more';
  }

  /// Up to two initials of the firm (or the partner's name).
  static String _initials(String text) {
    final words = text
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty && RegExp(r'[A-Za-z0-9]').hasMatch(w[0]))
        .toList();
    if (words.isEmpty) return 'M4';
    return words.take(2).map((w) => w[0].toUpperCase()).join();
  }

  String? _bornLine(Map<String, dynamic> u) {
    final raw = u['dob'];
    if (raw == null || raw.toString().isEmpty) return null;
    try {
      final d = DateTime.parse(raw.toString());
      return DateFormat('d MMM y').format(d);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    if (_loading) {
      return Scaffold(
        backgroundColor: scheme.surface,
        body: Center(
          child: SizedBox(
            width: 32,
            height: 32,
            child: CircularProgressIndicator.adaptive(
              strokeWidth: 3,
              valueColor: AlwaysStoppedAnimation<Color>(scheme.primary),
            ),
          ),
        ),
      );
    }

    final u = _effectiveUser();
    final name = _name(u);
    final email = u['email']?.toString() ?? '';
    final phone = u['phone']?.toString().isNotEmpty == true
        ? u['phone'].toString()
        : 'Not provided';
    final born = _bornLine(u);
    final avatarUrl = _avatarUrl(u);
    final firm = u['companyName']?.toString().trim();
    final rera = u['reraNumber']?.toString().trim();

    return Scaffold(
      backgroundColor: scheme.surface,
      body: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 280,
            child: IgnorePointer(
              child: Container(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(-0.8, -1),
                    radius: 1.2,
                    colors: [
                      const Color(0xFF0C312B).withValues(alpha: 0.06),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            // Edge-to-edge: content runs under the gesture bar so scrolling fills
            // the screen. Trailing padding keeps the last item reachable.
            bottom: false,
            child: SingleChildScrollView(
              // Clears the floating bar on every phone, not a fixed 120.
              padding: EdgeInsets.fromLTRB(
                28,
                8,
                28,
                navBarClearance(context),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text(
                        'MY PROFILE',
                        style: GoogleFonts.gelasio(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const Spacer(),
                      Material(
                        color: scheme.surfaceContainerHighest.withValues(
                          alpha: 0.85,
                        ),
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          onTap: () => context.push('/cp/settings'),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            width: 40,
                            height: 40,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: scheme.outlineVariant.withValues(
                                  alpha: 0.55,
                                ),
                              ),
                            ),
                            child: Icon(
                              LucideIcons.settings,
                              size: 20,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Divider(
                    height: 1,
                    thickness: 1,
                    color: scheme.outlineVariant.withValues(alpha: 0.45),
                  ),
                  const SizedBox(height: 16),
                  _profileCard(
                    context,
                    name: name,
                    email: email,
                    phone: phone,
                    born: born,
                    avatarUrl: avatarUrl,
                    scheme: scheme,
                    firm: firm,
                    rera: rera,
                  ),
                  const SizedBox(height: 32),
                  Text(
                    'TEAM & ACCESS',
                    style: GoogleFonts.gelasio(
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurfaceVariant,
                      letterSpacing: 2,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _teamAccessRow(
                    context,
                    // Re-read the team on return, so adds/removes show here.
                    onTap: () async {
                      await context.push('/cp/profile/employees');
                      if (mounted) _fetchEmployees();
                    },
                    scheme: scheme,
                  ),
                  const SizedBox(height: 28),
                  Text(
                    'QUICK ACTIONS',
                    style: GoogleFonts.gelasio(
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                      letterSpacing: 2,
                    ),
                  ),
                  const SizedBox(height: 12),
                  GridView.count(
                    // Web parity: `grid-cols-4` — one row of four, not 2x2.
                    crossAxisCount: 4,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                    childAspectRatio: 0.82,
                    children: [
                      _serviceTile(
                        context,
                        label: 'Visit',
                        icon: LucideIcons.building2,
                        onTap: () => context.push('/cp/visits'),
                        scheme: scheme,
                      ),
                      _serviceTile(
                        context,
                        label: 'Booking',
                        icon: LucideIcons.calendar,
                        onTap: () => context.push('/cp/booking/my-bookings'),
                        scheme: scheme,
                      ),
                      _serviceTile(
                        context,
                        label: 'Tracker',
                        icon: LucideIcons.clipboardList,
                        // Was '/cp/visits' — duplicated the Visit tile; the
                        // deck (p11) wants a shortcut to the CP Tracker.
                        onTap: () => context.push('/cp/tracker'),
                        scheme: scheme,
                      ),
                      _serviceTile(
                        context,
                        label: 'Book Visit',
                        icon: LucideIcons.mapPin,
                        onTap: () => context.push('/cp/booking/schedule-visit'),
                        scheme: scheme,
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () async {
                        final go = await showM4Dialog<bool>(
                          context: context,
                          iosAlert: (ctx) => M4IosAlert(
                            title: 'Log out',
                            message: 'Sign out of your partner account?',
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
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            content: const Text(
                              'Sign out of your partner account?',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('Cancel'),
                              ),
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: Text(
                                  'Log out',
                                  style: TextStyle(color: scheme.error),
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
                          border: Border.all(
                            color: scheme.error.withValues(alpha: 0.35),
                          ),
                          color: scheme.error.withValues(alpha: 0.08),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              LucideIcons.logOut,
                              size: 18,
                              color: scheme.error,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'LOG OUT',
                              style: GoogleFonts.gelasio(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: scheme.error,
                                letterSpacing: 2,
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
          ),
        ],
      ),
    );
  }

  Widget _profileCard(
    BuildContext context, {
    required String name,
    required String email,
    required String phone,
    required String? born,
    required String avatarUrl,
    required ColorScheme scheme,
    String? firm,
    String? rera,
  }) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
        color: scheme.surfaceContainerHighest,
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0C312B).withValues(
              alpha: scheme.brightness == Brightness.dark ? 0.35 : 0.08,
            ),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(22),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 96,
                      height: 96,
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        // Web parity: `rounded-full` — circular, not squared.
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: scheme.outlineVariant.withValues(alpha: 0.6),
                        ),
                        color: scheme.surfaceContainerHigh.withValues(
                          alpha: 0.35,
                        ),
                      ),
                      child: ClipOval(
                        // No logo uploaded: the firm's initials, not a photo.
                        child: avatarUrl.isEmpty
                            ? Container(
                                color: const Color(0xFF0C312B),
                                alignment: Alignment.center,
                                child: Text(
                                  _initials(
                                    (firm != null && firm.isNotEmpty)
                                        ? firm
                                        : name,
                                  ),
                                  style: GoogleFonts.gelasio(
                                    fontSize: 32,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFFF4EFE3),
                                  ),
                                ),
                              )
                            : CachedNetworkImage(
                          // The avatar's small copy (image_variants.dart).
                          imageUrl: sizedImageUrl(avatarUrl, ImageSize.thumb),
                          fit: BoxFit.cover,
                          alignment: Alignment.center,
                          // Decode by WIDTH only. Setting a width AND a
                          // height resizes the source to exactly that box
                          // and ignores its aspect ratio, so a portrait photo
                          // arrived already squashed into a square and
                          // BoxFit.cover had nothing left to crop — that is
                          // the stretch. One dimension keeps the proportions.
                          memCacheWidth:
                              (92 * MediaQuery.of(context).devicePixelRatio)
                                  .round(),
                          fadeInDuration: Duration.zero,
                          errorWidget: (_, __, ___) => Icon(
                            LucideIcons.user,
                            color: scheme.outline,
                            size: 54,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 22),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name.toUpperCase(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.gelasio(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                          height: 1.1,
                          letterSpacing: 0.2,
                        ),
                      ),
                      const SizedBox(height: 6),
                      // Web parity: phone (accent-colored) comes before email
                      // (muted, lowercase) — not the other way around.
                      Text(
                        phone.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: scheme.primary.withValues(alpha: 0.8),
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        email.toLowerCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface.withValues(alpha: 0.6),
                          letterSpacing: 0.2,
                        ),
                      ),
                      if ((firm != null && firm.isNotEmpty) ||
                          (rera != null && rera.isNotEmpty)) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            if (firm != null && firm.isNotEmpty)
                              _firmReraBadge(scheme, 'Firm: $firm'),
                            if (rera != null && rera.isNotEmpty)
                              _firmReraBadge(scheme, 'RERA: $rera'),
                          ],
                        ),
                      ],
                      if (born != null) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Icon(
                              LucideIcons.calendar,
                              size: 14,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                'BORN: $born',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.primary,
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
        ],
      ),
    );
  }

  Widget _firmReraBadge(ColorScheme scheme, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.22)),
      ),
      child: Text(
        text.toUpperCase(),
        style: GoogleFonts.inter(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: scheme.primary,
          letterSpacing: 0.6,
        ),
      ),
    );
  }

  Widget _serviceTile(
    BuildContext context, {
    required String label,
    required IconData icon,
    required VoidCallback onTap,
    required ColorScheme scheme,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        final desired = (maxW * 0.58).clamp(72.0, 100.0);
        // Room the label and the tile's own padding need underneath the icon
        // box: 2 + 2 padding, the 6px gap, and one line at 9.5 x 1.15.
        final labelRoom =
            4 + 6 + MediaQuery.textScalerOf(context).scale(9.5) * 1.15;
        final available = constraints.maxHeight - labelRoom;
        // The clamp above floors the box at 72, which on a 70-wide cell is
        // taller than the cell can hold — that is the overflow. Cap it by
        // what is actually there; on wider screens available exceeds the
        // desired size and nothing changes.
        final side =
            (available.isFinite && available > 0 && available < desired)
            ? available
            : desired;
        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(24),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: side,
                    height: side,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: scheme.outlineVariant.withValues(alpha: 0.45),
                        ),
                        color: scheme.surfaceContainerHigh.withValues(
                          alpha: 0.4,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        icon,
                        size: 24,
                        color: scheme.onSurface,
                        // The icon font has a single thin weight: copies a
                        // fraction of a point to each side thicken the lines.
                        shadows: [
                          for (final offset in const [
                            Offset(0.2, 0),
                            Offset(-0.2, 0),
                            Offset(0, 0.2),
                            Offset(0, -0.2),
                          ])
                            Shadow(color: scheme.onSurface, offset: offset),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  // One line that shrinks to fit the cell: wrapping broke
                  // "BOOKING" mid-word at large text and the cell (sized for
                  // one line) clipped the second line of "BOOK VISIT".
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label.toUpperCase(),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        style: GoogleFonts.inter(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                          letterSpacing: 1.2,
                          height: 1.15,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // Web parity: a single "Employee Management" row (icon + title only, no
  // subtitle) linking out to the dedicated CpEmployeesScreen — the web page
  // doesn't inline the employee list/add-employee UI on this screen either.
  Widget _teamAccessRow(
    BuildContext context, {
    required VoidCallback onTap,
    required ColorScheme scheme,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.35),
            ),
            color: scheme.surfaceContainerHighest,
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.4),
                  ),
                  color: scheme.surfaceContainerHigh.withValues(alpha: 0.5),
                ),
                child: Icon(
                  LucideIcons.users,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'EMPLOYEE MANAGEMENT',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    // The partner's team at a glance: count + first names.
                    if (_employees != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        _teamSummary(_employees!),
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: scheme.onSurfaceVariant,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              Icon(
                LucideIcons.chevronRight,
                size: 18,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
