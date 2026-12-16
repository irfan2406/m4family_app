import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/utils/cp_bookings.dart';
import 'package:m4_mobile/core/utils/partner_cache_key.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/cp_shell_provider.dart';
import 'package:m4_mobile/presentation/widgets/cp_bottom_nav.dart';
import 'package:m4_mobile/presentation/widgets/cp_sidebar_menu.dart';
import 'package:url_launcher/url_launcher.dart';

/// Web `/cp/booking/my-bookings` — `GET /api/bookings/my` (CP sees `cp` bookings).
class CpMyBookingsScreen extends ConsumerStatefulWidget {
  const CpMyBookingsScreen({super.key});

  @override
  ConsumerState<CpMyBookingsScreen> createState() => _CpMyBookingsScreenState();
}

class _CpMyBookingsScreenState extends ConsumerState<CpMyBookingsScreen> {
  List<dynamic> _list = [];
  bool _loading = true;
  final _searchController = TextEditingController();
  String _searchQuery = '';
  String _selectedProject = 'All Properties';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _projectNameOf(dynamic raw) {
    final b = _m(raw) ?? const <String, dynamic>{};
    return _s(_m(b['project'])?['title'], 'M4 Property');
  }

  // ["All Properties", ...unique property names].
  List<String> _projectNames() {
    final names = <String>{};
    for (final raw in _list) {
      names.add(_projectNameOf(raw));
    }
    return ['All Properties', ...names];
  }

  // Web parity: client-side search (client name / project / unit / id) + filter.
  List<dynamic> _filteredBookings() {
    final q = _searchQuery.toLowerCase().trim();
    return _list.where((raw) {
      final b = _m(raw) ?? const <String, dynamic>{};
      final projectName = _projectNameOf(raw);
      final clientName = _s(b['name']);
      final unitNo = _s(b['unitNumber'], _s(b['unitNo']));
      final id = _s(b['bookingId'], _s(b['_id'], _s(b['id'])));
      final matchesSearch =
          q.isEmpty ||
          clientName.toLowerCase().contains(q) ||
          projectName.toLowerCase().contains(q) ||
          unitNo.toLowerCase().contains(q) ||
          id.toLowerCase().contains(q);
      final matchesProject =
          _selectedProject == 'All Properties' ||
          projectName == _selectedProject;
      return matchesSearch && matchesProject;
    }).toList();
  }

  static String _s(dynamic v, [String fallback = '']) {
    if (v == null) return fallback;
    final out = v.toString().trim();
    return out.isEmpty ? fallback : out;
  }

  static int _i(dynamic v, [int fallback = 0]) {
    if (v == null) return fallback;
    if (v is int) return v;
    if (v is num) return v.round();
    return int.tryParse(v.toString()) ?? fallback;
  }

  static DateTime? _dt(dynamic v) {
    if (v == null) return null;
    if (v is DateTime) return v;
    return DateTime.tryParse(v.toString());
  }

  static Map<String, dynamic>? _m(dynamic v) =>
      v is Map ? v.cast<String, dynamic>() : null;

  /// Before it was kept per partner, one saved list served whoever signed in.
  static const _oldBookingsCacheKey = 'cp_bookings_cache';

  String? get _bookingsCacheKey =>
      partnerCacheKey(_oldBookingsCacheKey, ref.read(authProvider).user);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Show the last-loaded bookings instantly, then refresh in the background
      // so reopening feels fast even when the backend is slow.
      await _loadCachedBookings();
      _load();
    });
  }

  Future<void> _loadCachedBookings() async {
    try {
      final key = _bookingsCacheKey;
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_oldBookingsCacheKey);
      final cached = key == null ? null : prefs.getString(key);
      if (cached == null || !mounted || _list.isNotEmpty) return;
      final list = jsonDecode(cached);
      if (list is List && list.isNotEmpty) {
        setState(() {
          _list = List<dynamic>.from(list);
          _loading = false; // cache shown; _load() still refreshes in bg
        });
      }
    } catch (_) {}
  }

  Future<void> _load({bool retried = false}) async {
    // Only show the blocking spinner when there is nothing to display yet;
    // otherwise the cached list stays on screen while we refresh behind it.
    if (_list.isEmpty) setState(() => _loading = true);
    try {
      final key = _bookingsCacheKey;
      final next = await fetchAllCpBookings(
        ref.read(apiClientProvider),
        onFirstPage: (bookings) {
          // Something to look at already, unless there is a list on screen.
          if (!mounted || _list.isNotEmpty) return;
          setState(() {
            _list = bookings;
            _loading = false;
          });
        },
        onScreen: () => _list,
      );
      if (!mounted) return;
      if (next != null) {
        setState(() => _list = next);
        if (key != null) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(key, jsonEncode(next));
        }
      }
    } on TimeoutException {
      // A cold-started backend recovers with a single silent auto-retry.
      if (!retried && mounted) return _load(retried: true);
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _openExternal(String url) async {
    final u = Uri.tryParse(url);
    if (u == null) return;
    await launchUrl(u, mode: LaunchMode.externalApplication);
  }

  ({Color bg, Color border, Color fg}) _statusColors(
    ColorScheme scheme,
    String status,
  ) {
    final s = status.toLowerCase();
    if (s.contains('confirmed') || s.contains('allotted')) {
      const fg = Color(0xFF163A2C);
      return (
        bg: fg.withValues(alpha: 0.10),
        border: fg.withValues(alpha: 0.20),
        fg: fg,
      );
    }
    if (s.contains('pending')) {
      const fg = Color(0xFF0C312B);
      return (
        bg: fg.withValues(alpha: 0.10),
        border: fg.withValues(alpha: 0.20),
        fg: fg,
      );
    }
    return (
      bg: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
      border: scheme.outline.withValues(alpha: 0.18),
      fg: scheme.onSurface.withValues(alpha: 0.60),
    );
  }

  Widget _glassCard({
    required Widget child,
    required bool isDark,
    EdgeInsets padding = const EdgeInsets.all(22),
  }) {
    final border = (isDark ? Colors.white : const Color(0xFF0C312B)).withValues(
      alpha: 0.08,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(40),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            // Web parity: glass-card is a bright WHITE card in light mode (it
            // pops off the background via the shadow), not a grey tint. In dark
            // mode it uses the home page's neutral card colour (0xFF141B3A) so
            // every card across the app reads as one cohesive system.
            color: isDark ? const Color(0xFF141B3A) : const Color(0xFFF4EFE3),
            borderRadius: BorderRadius.circular(40),
            border: Border.all(color: border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.15),
                blurRadius: 50,
                offset: const Offset(0, 20),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _pillButton({
    required IconData icon,
    required VoidCallback? onTap,
    required ColorScheme scheme,
    required bool isDark,
    Color? iconColor,
  }) {
    final border = (isDark ? Colors.white : const Color(0xFF0C312B)).withValues(
      alpha: 0.08,
    );
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: scheme.surface.withValues(alpha: isDark ? 0.06 : 0.8),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border),
        ),
        child: Icon(
          icon,
          size: 18,
          color: (iconColor ?? scheme.primary).withValues(alpha: 0.7),
        ),
      ),
    );
  }

  Widget _bookingCard(Map<String, dynamic> b) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final proj = _m(b['project']) ?? const <String, dynamic>{};
    final loc = _m(proj['location']);

    final id = _s(b['bookingId'], _s(b['_id'], _s(b['id'], '')));
    final projectName = _s(proj['title'], 'M4 Property');
    final location = _s(loc?['name'], _s(proj['location'], 'Mumbai'));
    // Web: projectType = project.category.name || project.type || "Residential".
    final projectType = _s(
      _m(proj['category'])?['name'],
      _s(proj['type'], 'Residential'),
    );
    final unitNo = _s(b['unitNumber'], _s(b['unitNo'], 'N/A'));
    final configuration = _s(b['configuration'], 'Standard');

    final created =
        _dt(b['createdAt']) ?? _dt(b['bookingDate']) ?? _dt(b['scheduledDate']);
    // Web: toLocaleDateString() → M/d/yyyy (e.g. 6/19/2026).
    final bookingDate = created != null
        ? DateFormat('M/d/yyyy').format(created.toLocal())
        : 'N/A';

    final status = _s(b['status'], 'Pending');
    final paymentProgress = _i(b['paymentProgress'], 0).clamp(0, 100);

    final clientName = _s(b['name'], 'N/A');
    final clientEmail = _s(b['email'], 'N/A');
    final clientPhone = _s(b['phone'], 'N/A');
    final employee = _m(b['employeeId']);
    final employeeName = _s(employee?['name'], _s(b['employeeName'], 'Global'));

    final st = _statusColors(scheme, status);
    final onSurf = scheme.onSurface;
    final muted = onSurf.withValues(alpha: isDark ? 0.68 : 0.6);

    return _glassCard(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: scheme.primary.withValues(alpha: 0.20),
                  ),
                ),
                child: Icon(
                  LucideIcons.building2,
                  size: 22,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      projectName.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                        color: onSurf,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(
                          LucideIcons.mapPin,
                          size: 14,
                          color: scheme.primary.withValues(alpha: 0.55),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            location,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 1.2,
                              color: muted,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          width: 3,
                          height: 3,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: scheme.onSurface.withValues(alpha: 0.25),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          projectType.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.2,
                            color: scheme.primary.withValues(alpha: 0.8),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: st.bg,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: st.border),
                ),
                child: Text(
                  status.toUpperCase(),
                  style: GoogleFonts.gelasio(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.8,
                    color: st.fg,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: _kv(
                  label: 'EMPLOYEE NAME',
                  value: employeeName.toUpperCase(),
                  icon: LucideIcons.userCheck,
                  scheme: scheme,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: _kv(
                    // Web parity: unit specs are bold, NOT italic.
                    label: 'UNIT SPECS',
                    value: '#$unitNo • $configuration'.toUpperCase(),
                    icon: null,
                    scheme: scheme,
                    rightAlign: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _kv(
                  label: 'LOCK-IN DATE',
                  value: bookingDate.toUpperCase(),
                  icon: LucideIcons.calendar,
                  scheme: scheme,
                  iconAlpha: 0.55,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: _kv(
                    label: 'CLIENT NAME',
                    value: clientName.toUpperCase(),
                    icon: LucideIcons.user,
                    scheme: scheme,
                    rightAlign: true,
                    iconAfter: true,
                    iconAlpha: 0.55,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: onSurf.withValues(alpha: isDark ? 0.06 : 0.035),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: (isDark ? Colors.white : const Color(0xFF0C312B))
                    .withValues(alpha: 0.06),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: scheme.primary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    // Shrinks to fit instead of cutting off: at 9px with
                    // wide tracking the heading needs ~235dp, more than this
                    // row has on 320–360dp phones.
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'MILESTONE PAYMENT PROGRESSION',
                          maxLines: 1,
                          style: GoogleFonts.gelasio(
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 2.0,
                            color: muted.withValues(alpha: 0.85),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '$paymentProgress%',
                      style: GoogleFonts.inter(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        fontStyle: FontStyle.italic,
                        color: scheme.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    height: 10,
                    // Web parity (bg-black/20): a clearly-visible track so the
                    // empty bar shows on every card, even at 0%. width:infinity
                    // guarantees the full-width track renders when the fill is 0.
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: (isDark ? Colors.white : const Color(0xFF0C312B))
                          .withValues(alpha: isDark ? 0.28 : 0.18),
                    ),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: paymentProgress / 100.0),
                      duration: const Duration(milliseconds: 900),
                      curve: Curves.easeOutCirc,
                      builder: (_, v, __) {
                        return FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: v.clamp(0.0, 1.0),
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  scheme.primary.withValues(alpha: 0.65),
                                  scheme.primary,
                                  scheme.primary.withValues(alpha: 0.9),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _pillButton(
                icon: LucideIcons.phone,
                onTap: (clientPhone.isNotEmpty && clientPhone != 'N/A')
                    ? () => _openExternal('tel:$clientPhone')
                    : null,
                scheme: scheme,
                isDark: isDark,
              ),
              const SizedBox(width: 10),
              // Web parity: WhatsApp (green MessageCircle) — wa.me with the
              // client's digits, prefixed 91 when it's a 10-digit number.
              _pillButton(
                icon: LucideIcons.messageCircle,
                iconColor: const Color(0xFF163A2C),
                onTap: (clientPhone.isNotEmpty && clientPhone != 'N/A')
                    ? () {
                        final clean = clientPhone.replaceAll(RegExp(r'\D'), '');
                        final num = clean.length == 10 ? '91$clean' : clean;
                        _openExternal('https://wa.me/$num');
                      }
                    : null,
                scheme: scheme,
                isDark: isDark,
              ),
              const SizedBox(width: 10),
              _pillButton(
                icon: LucideIcons.mail,
                onTap: (clientEmail.isNotEmpty && clientEmail != 'N/A')
                    ? () => _openExternal('mailto:$clientEmail')
                    : null,
                scheme: scheme,
                isDark: isDark,
              ),
              const Spacer(),
              if (id.isNotEmpty)
                // Web parity: tracking id in a rounded pill, non-italic.
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: onSurf.withValues(alpha: 0.03),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: (isDark ? Colors.white : const Color(0xFF0C312B))
                          .withValues(alpha: 0.06),
                    ),
                  ),
                  child: Text(
                    'CP-TRK / ${id.substring(id.length - (id.length >= 8 ? 8 : id.length)).toUpperCase()}',
                    style: GoogleFonts.gelasio(
                      fontSize: 8,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.5,
                      color: muted.withValues(alpha: 0.75),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _kv({
    required String label,
    required String value,
    required ColorScheme scheme,
    IconData? icon,
    bool rightAlign = false,
    bool italic = false,
    bool iconAfter = false,
    double iconAlpha = 1.0,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final onSurf = scheme.onSurface;
    final muted = onSurf.withValues(alpha: isDark ? 0.68 : 0.68);

    final labelW = Text(
      label,
      style: GoogleFonts.gelasio(
        fontSize: 9,
        fontWeight: FontWeight.w700,
        letterSpacing: 2.4,
        color: muted.withValues(alpha: 0.68),
      ),
    );

    final valueW = Text(
      value,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: rightAlign ? TextAlign.right : TextAlign.left,
      style: GoogleFonts.inter(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        fontStyle: italic ? FontStyle.italic : FontStyle.normal,
        letterSpacing: -0.1,
        color: onSurf.withValues(alpha: 0.82),
      ),
    );

    final iconW = icon == null
        ? const SizedBox.shrink()
        : Icon(
            icon,
            size: 16,
            color: scheme.primary.withValues(alpha: iconAlpha),
          );

    Widget row;
    if (icon == null) {
      row = valueW;
    } else if (iconAfter) {
      row = Row(
        mainAxisAlignment: rightAlign
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: [
          Flexible(child: valueW),
          const SizedBox(width: 8),
          iconW,
        ],
      );
    } else {
      row = Row(
        mainAxisAlignment: rightAlign
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: [
          iconW,
          const SizedBox(width: 8),
          Flexible(child: valueW),
        ],
      );
    }

    return Column(
      crossAxisAlignment: rightAlign
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [labelW, const SizedBox(height: 6), row],
    );
  }

  // Web parity: a real-time search field + project filter dropdown, sitting
  // as a second row under the header.
  Widget _buildSearchAndFilter(ColorScheme scheme, bool isDark) {
    final border = (isDark ? Colors.white : const Color(0xFF0C312B)).withValues(
      alpha: 0.08,
    );
    final fill = scheme.surface.withValues(alpha: isDark ? 0.06 : 0.5);
    final projects = _projectNames();
    final value = projects.contains(_selectedProject)
        ? _selectedProject
        : 'All Properties';
    return Row(
      children: [
        Expanded(
          child: Container(
            height: 44,
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: border),
            ),
            child: TextField(
              controller: _searchController,
              onChanged: (v) => setState(() => _searchQuery = v),
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                letterSpacing: 1,
              ),
              decoration: InputDecoration(
                hintText: 'Search Bookings',
                hintStyle: GoogleFonts.inter(
                  fontSize: 9,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 1,
                  color: scheme.onSurface.withValues(alpha: 0.68),
                ),
                prefixIcon: Icon(
                  LucideIcons.search,
                  size: 16,
                  color: scheme.onSurface.withValues(alpha: 0.4),
                ),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: Icon(
                          LucideIcons.x,
                          size: 14,
                          color: scheme.onSurface.withValues(alpha: 0.4),
                        ),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Container(
          width: 132,
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border),
          ),
          // The grey slab over the selected row is Theme.focusColor, which is
          // 0x1F000000 by default — 12% black, which on this cream page reads
          // as a dirty grey band and is most of why the open menu looked
          // broken. The framework paints that row from the ambient theme
          // (material/dropdown.dart:238) and never reads
          // DropdownButton.focusColor, which only reaches the closed button
          // (dropdown.dart:1768) — so it can only be replaced here.
          child: Theme(
            data: Theme.of(
              context,
            ).copyWith(focusColor: scheme.onSurface.withValues(alpha: 0.06)),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: value,
                isExpanded: true,
                isDense: true,
                // Matches the search box and the button it drops from; the
                // menu had square corners against two 16-radius boxes.
                borderRadius: BorderRadius.circular(16),
                // 8 is the default and drops a heavy shadow over the header.
                elevation: 3,
                // So a long project list cannot cover the page.
                menuMaxHeight: 280,
                icon: Icon(
                  LucideIcons.chevronDown,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
                style: GoogleFonts.inter(
                  fontSize: 9,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.8,
                  color: scheme.onSurface,
                ),
                items: projects
                    .map(
                      (n) => DropdownMenuItem(
                        value: n,
                        child: Text(
                          n.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) =>
                    setState(() => _selectedProject = v ?? 'All Properties'),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cpIdx = ref.watch(cpNavigationIndexProvider);
    final filtered = _filteredBookings();

    return Scaffold(
      extendBody: true,
      drawer: const CpSidebarMenu(),
      body: Stack(
        children: [
          Positioned.fill(
            // Flat page base (matches the Performance Tracker / home page): the
            // old primary tint at the top washed the background to grey.
            child: ColoredBox(color: scheme.surface),
          ),
          SafeArea(
            // Edge-to-edge: content runs under the gesture bar so scrolling fills
            // the screen. Trailing padding keeps the last item reachable.
            bottom: false,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          InkWell(
                            onTap: () => context.pop(),
                            borderRadius: BorderRadius.circular(16),
                            child: Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: scheme.surface,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color:
                                      (isDark
                                              ? Colors.white
                                              : const Color(0xFF0C312B))
                                          .withValues(alpha: 0.10),
                                ),
                              ),
                              child: Icon(
                                LucideIcons.chevronLeft,
                                color: scheme.onSurface.withValues(alpha: 0.65),
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'CLIENT BOOKINGS',
                                  style: GoogleFonts.inter(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: -0.2,
                                    color: scheme.onSurface,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      _buildSearchAndFilter(scheme, isDark),
                    ],
                  ),
                ),
                Expanded(
                  // Only block with the spinner when there's nothing to show;
                  // if cached bookings are present, keep them visible while the
                  // background refresh runs.
                  child: (_loading && _list.isEmpty)
                      ? Center(
                          child: SizedBox(
                            width: 40,
                            height: 40,
                            child: CircularProgressIndicator.adaptive(
                              valueColor: AlwaysStoppedAnimation<Color>(
                                scheme.primary,
                              ),
                              strokeWidth: 3.5,
                            ),
                          ),
                        )
                      : RefreshIndicator.adaptive(
                          onRefresh: _load,
                          child: filtered.isEmpty
                              ? ListView(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    18,
                                    16,
                                    120,
                                  ),
                                  children: [
                                    _glassCard(
                                      isDark: isDark,
                                      child: Column(
                                        children: [
                                          Icon(
                                            LucideIcons.clock,
                                            size: 34,
                                            color: scheme.onSurface.withValues(
                                              alpha: 0.18,
                                            ),
                                          ),
                                          const SizedBox(height: 14),
                                          Text(
                                            'NO ACTIVE BOOKINGS DISCOVERED YET',
                                            textAlign: TextAlign.center,
                                            style: GoogleFonts.gelasio(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: 2.8,
                                              color: scheme.onSurface
                                                  .withValues(alpha: 0.68),
                                            ),
                                          ),
                                          const SizedBox(height: 10),
                                          TextButton(
                                            onPressed: () =>
                                                context.push('/cp/visits'),
                                            child: Text(
                                              'CHECK SCHEDULED VISITS',
                                              style: GoogleFonts.gelasio(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w700,
                                                letterSpacing: 2.4,
                                                color: scheme.primary,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                )
                              : ListView.builder(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    10,
                                    16,
                                    120,
                                  ),
                                  itemCount: filtered.length,
                                  itemBuilder: (_, i) {
                                    final raw = filtered[i];
                                    final b =
                                        _m(raw) ?? const <String, dynamic>{};
                                    return Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: 16,
                                      ),
                                      child: _bookingCard(b),
                                    );
                                  },
                                ),
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: CpBottomNav(
        currentIndex: cpIdx,
        onTap: (i) {
          context.go('/home');
          ref.read(cpNavigationIndexProvider.notifier).state = i;
        },
      ),
    );
  }
}
