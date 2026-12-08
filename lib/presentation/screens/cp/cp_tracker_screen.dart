import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/presentation/widgets/m4_filter_dropdown.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/cp_shell_provider.dart';

import 'package:m4_mobile/presentation/widgets/cp_sidebar_menu.dart';

/// Web `/cp/tracker` — `GET /api/cp/tracker`, leads for visits, pipeline cards.
class CpTrackerScreen extends ConsumerStatefulWidget {
  const CpTrackerScreen({super.key, this.embeddedInShell = false});

  /// When true (main shell tab), hide back button — matches web bottom-nav UX.
  final bool embeddedInShell;

  @override
  ConsumerState<CpTrackerScreen> createState() => _CpTrackerScreenState();
}

class _CpTrackerScreenState extends ConsumerState<CpTrackerScreen> {
  List<dynamic> _trackers = [];
  Map<String, dynamic>? _summary;
  List<dynamic> _meetings = [];
  bool _loading = true;
  String _search = '';
  String _statusFilter = 'All';
  DateTime _month = DateTime.now();
  DateTime? _selectedDay;

  static const _statuses = [
    'All',
    'Pending',
    'In Progress',
    'Completed',
    'Cancelled',
  ];

  /// Each status's dot in the filter menu.
  static const _statusColors = <String, Color>{
    'All': Color(0xFF0C312B),
    'Pending': Color(0xFFC9932E),
    'In Progress': Color(0xFF3E7CB1),
    'Completed': Color(0xFF2E7D32),
    'Cancelled': Color(0xFFC65B46),
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // Keep any rows already on screen visible while refreshing - showing the
    // blocking spinner every time is what made this feel slow.
    if (_trackers.isEmpty) setState(() => _loading = true);
    try {
      final api = ref.read(apiClientProvider);
      final qp = <String, dynamic>{};
      if (_statusFilter != 'All') qp['status'] = _statusFilter;
      final tr = await api.getCpTracker(queryParameters: qp);
      if (tr.statusCode == 200 && tr.data['status'] == true) {
        final d = tr.data['data'];
        if (d is List) _trackers = List<dynamic>.from(d);
        final s = tr.data['summary'];
        if (s is Map) _summary = Map<String, dynamic>.from(s);
      }
      try {
        final lr = await api.getLeads(queryParameters: {'source': 'cp'});
        if (lr.statusCode == 200 && lr.data['status'] == true) {
          final list = lr.data['data'];
          if (list is List) {
            _meetings = list.where((l) {
              final st = (l['status'] ?? '').toString().toLowerCase();
              return st.contains('site') ||
                  st.contains('visit') ||
                  l['visitDate'] != null;
            }).toList();
          }
        }
      } catch (_) {}
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  List<dynamic> get _filtered {
    return _trackers.where((t) {
      final q = _search.toLowerCase();
      final name = (t['customerName'] ?? '').toString().toLowerCase();
      final proj = (t['project'] ?? '').toString().toLowerCase();
      final searchOk = q.isEmpty || name.contains(q) || proj.contains(q);
      if (_selectedDay == null) return searchOk;
      final u = t['updatedAt'];
      if (u == null) return false;
      final dt = DateTime.tryParse(u.toString());
      if (dt == null) return searchOk;
      return searchOk &&
          dt.year == _selectedDay!.year &&
          dt.month == _selectedDay!.month &&
          dt.day == _selectedDay!.day;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fmt = NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 0,
    );

    return Scaffold(
      backgroundColor: scheme.surface,
      drawer: const CpSidebarMenu(),
      body: SafeArea(
        // Edge-to-edge: content runs under the gesture bar so scrolling fills
        // the screen. Trailing padding keeps the last item reachable.
        bottom: false,
        child: Column(
          children: [
            _buildCustomHeader(scheme),
            Expanded(
              child: _loading
                  ? const Center(
                      child: CircularProgressIndicator.adaptive(
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.black),
                        strokeWidth: 2,
                      ),
                    )
                  : RefreshIndicator.adaptive(
                      onRefresh: _load,
                      color: Colors.black,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 96),
                        children: [
                          const SizedBox(height: 12),
                          _buildStatBar(scheme),
                          const SizedBox(height: 24),
                          _buildSearchAndFilter(scheme),
                          const SizedBox(height: 24),
                          ..._filtered.map(
                            (t) => _buildPipelineCard(t, scheme, fmt),
                          ),
                          const SizedBox(height: 32),
                          _buildPulseCalendar(scheme),
                          const SizedBox(height: 40),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCustomHeader(ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              IconButton(
                // Back = go back if pushed, else return to the CP Home tab.
                // (Was wrongly wired to '/cp/hub', which opened Partner Hub.)
                onPressed: () {
                  if (Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  } else {
                    context.go('/home');
                    ref.read(cpNavigationIndexProvider.notifier).state = 0;
                  }
                },
                icon: const Icon(LucideIcons.arrowLeft, size: 18),
                style: IconButton.styleFrom(
                  backgroundColor: scheme.onSurface.withValues(alpha: 0.05),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ),
          Column(
            children: [
              Row(
                children: [
                  Text(
                    'SUCCESS PIPELINE',
                    style: GoogleFonts.gelasio(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                      letterSpacing: 1.5,
                    ),
                  ),
                ],
              ),
            ],
          ),
          IconButton(
            onPressed: () => context.push('/cp/profile/settings'),
            icon: const Icon(LucideIcons.settings, size: 18),
            style: IconButton.styleFrom(
              backgroundColor: scheme.onSurface.withValues(alpha: 0.05),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatBar(ColorScheme scheme) {
    final s = _summary ?? {};
    // Backend now carries summary.leadCounts = { visits, interested,
    // notInterested, closed }. The tracker tiles show exactly those four.
    final lc = s['leadCounts'];
    final counts = lc is Map ? lc : const {};

    int cnt(List<String> keys, [int fallback = 0]) {
      for (final k in keys) {
        final v = counts[k];
        if (v is num) return v.toInt();
        if (v is String) {
          final n = int.tryParse(v.trim());
          if (n != null) return n;
        }
      }
      return fallback;
    }

    // Fall back to the previously-derived values only if a count is missing,
    // so the tiles never regress to blanks before the backend field lands.
    final visits = cnt(['visits'], _meetings.length);
    final interested = cnt(['interested']);
    final notInterested = cnt(['notInterested', 'not_interested']);
    // "Closed Business" = leadCounts.closed (was a count of COMPLETED trackers).
    final closed = cnt(['closed'], _settledCount());

    return Row(
      children: [
        Expanded(
          child: _statBox(
            LucideIcons.calendar,
            'VISITS',
            '$visits',
            const Color(0xFF0C312B),
            scheme,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _statBox(
            LucideIcons.thumbsUp,
            'INTERESTED',
            '$interested',
            const Color(0xFF2E7D32),
            scheme,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _statBox(
            LucideIcons.thumbsDown,
            'NOT INTERESTED',
            '$notInterested',
            const Color(0xFFC65B46),
            scheme,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _statBox(
            LucideIcons.briefcase,
            'CLOSED',
            '$closed',
            const Color(0xFF163A2C),
            scheme,
          ),
        ),
      ],
    );
  }

  /// How many prospects are settled — a COUNT, not a rupee amount. Prefers a
  /// count the backend summary carries; otherwise counts the loaded trackers
  /// that reached the COMPLETED status (what the SETTLED lifecycle chip marks).
  int _settledCount() {
    final s = _summary ?? {};
    for (final k in const [
      'settled',
      'completed',
      'completedTrackers',
      'totalCompleted',
      'settledCount',
      'completedCount',
    ]) {
      final v = s[k];
      if (v is num) return v.toInt();
      if (v is String) {
        final n = int.tryParse(v.trim());
        if (n != null) return n;
      }
    }
    return _trackers
        .where(
          (t) => (t['status'] ?? '').toString().toUpperCase() == 'COMPLETED',
        )
        .length;
  }

  Widget _statBox(
    IconData icon,
    String label,
    String value,
    Color iconColor,
    ColorScheme scheme,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          // Web parity: colored icon in a tinted rounded tile.
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Center(child: Icon(icon, color: iconColor, size: 14)),
          ),
          const SizedBox(height: 7),
          // Reserve two lines so single- and two-word labels ("VISITS" vs
          // "NOT INTERESTED") keep the value rows across all four tiles aligned.
          SizedBox(
            height: 24,
            child: Center(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface.withValues(alpha: 0.68),
                  letterSpacing: 0.2,
                  height: 1.15,
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              maxLines: 1,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchAndFilter(ColorScheme scheme) {
    return Row(
      children: [
        Expanded(
          child: Container(
            height: 48,
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.3),
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Icon(
                  LucideIcons.search,
                  size: 18,
                  color: scheme.onSurface.withValues(alpha: 0.3),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    onChanged: (v) => setState(() => _search = v),
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Search Prospects',
                      hintStyle: GoogleFonts.gelasio(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface.withValues(alpha: 0.62),
                        letterSpacing: 1.5,
                      ),
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        // Status filter — the app's shared filter dropdown: a pill with the
        // status's colour dot, opening a cream menu card.
        M4FilterDropdown<String>(
          value: _statusFilter,
          options: [
            for (final st in _statuses)
              M4FilterOption(
                value: st,
                label: st,
                color: _statusColors[st] ?? const Color(0xFF0C312B),
              ),
          ],
          onChanged: (v) {
            setState(() => _statusFilter = v);
            _load();
          },
        ),
      ],
    );
  }

  Widget _buildPipelineCard(dynamic t, ColorScheme scheme, NumberFormat fmt) {
    final status = (t['status'] ?? 'PENDING').toString().toUpperCase();
    final isCompleted = status == 'COMPLETED';

    final isDark = scheme.brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(20),
        // Web parity: subtle border + a prominent shadow-2xl so every card
        // has a clear, consistent outline that lifts off the background.
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.45),
          width: 1,
        ),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 40,
                  offset: const Offset(0, 20),
                ),
              ],
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Row(
                  children: [
                    // Web parity: text-primary (dark) UserCircle on a dark-tint
                    // rounded tile — the CP primary is near-black, not purple.
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: scheme.onSurface.withValues(alpha: 0.07),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: scheme.onSurface.withValues(alpha: 0.12),
                        ),
                      ),
                      child: Icon(
                        LucideIcons.userCircle2,
                        size: 26,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            (t['customerName'] ?? 'UNKNOWN')
                                .toString()
                                .toUpperCase(),
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface,
                              letterSpacing: 0.5,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Row(
                            children: [
                              Icon(
                                LucideIcons.home,
                                size: 12,
                                color: scheme.onSurface.withValues(alpha: 0.3),
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  (t['project'] ?? 'PROJECT')
                                      .toString()
                                      .toUpperCase(),
                                  style: GoogleFonts.inter(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: scheme.onSurface.withValues(
                                      alpha: 0.62,
                                    ),
                                    letterSpacing: 1,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        // Web parity: Pending = bg-muted with a subtle border.
                        color: isCompleted
                            ? Colors.green.withValues(alpha: 0.1)
                            : scheme.onSurface.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isCompleted
                              ? Colors.green.withValues(alpha: 0.25)
                              : scheme.outlineVariant.withValues(alpha: 0.78),
                        ),
                      ),
                      child: Text(
                        status,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: isCompleted
                              ? Colors.green[700]
                              : scheme.onSurface.withValues(alpha: 0.68),
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                // Web parity: bordered box, two columns divided by a rule,
                // colored section labels + key(left)/value(right) rows.
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: scheme.onSurface.withValues(alpha: 0.02),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: scheme.outlineVariant.withValues(alpha: 0.2),
                    ),
                  ),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _infoCol(
                            'PROPERTY INFO',
                            // Web parity: text-primary/40 (dark), not purple.
                            scheme.onSurface,
                            [
                              // Web `||` treats '' as falsy, so blank values
                              // must fall back to TBD / N/A too.
                              ('UNIT', _val(t['unit'], 'TBD')),
                              (
                                'TYPE',
                                _val(t['config'] ?? t['configuration'], 'N/A'),
                              ),
                            ],
                            scheme,
                          ),
                        ),
                        Container(
                          width: 1,
                          margin: const EdgeInsets.symmetric(horizontal: 14),
                          color: scheme.outlineVariant.withValues(alpha: 0.25),
                        ),
                        Expanded(
                          child: _infoCol(
                            'FINANCIAL PULSE',
                            const Color(0xFF163A2C),
                            [('VISITS', _val(t['visits'], '0'))],
                            scheme,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            decoration: BoxDecoration(
              color: scheme.onSurface.withValues(alpha: 0.02),
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(32),
              ),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.1),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      LucideIcons.creditCard,
                      size: 14,
                      color: scheme.onSurface.withValues(alpha: 0.3),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'VERIFICATION LIFECYCLE',
                      style: GoogleFonts.gelasio(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface.withValues(alpha: 0.62),
                        letterSpacing: 1.5,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                // Web parity: 3 chips (Settled / Initiated / Cleared).
                Row(
                  children: [
                    Expanded(
                      child: _verifyChip('SETTLED', isCompleted, false, scheme),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _verifyChip(
                        'INITIATED',
                        isCompleted,
                        false,
                        scheme,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _verifyChip('CLEARED', false, true, scheme),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Returns [value] unless it's null or blank, in which case [fallback]
  // (web parity: `value || fallback` treats '' as falsy).
  String _val(dynamic value, String fallback) {
    final s = (value ?? '').toString().trim();
    return s.isEmpty ? fallback : s;
  }

  // Web parity: a section with a colored label + key/value rows
  // (key faded left, value bold-dark right).
  Widget _infoCol(
    String title,
    Color titleColor,
    List<(String, String)> rows,
    ColorScheme scheme,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: titleColor.withValues(alpha: 0.82),
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 10),
        ...rows.map(
          (r) => Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  r.$1,
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: scheme.onSurface.withValues(alpha: 0.62),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  r.$2.toUpperCase(),
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface.withValues(alpha: 0.92),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // Web parity: verification-lifecycle chip (rounded box; active tinted,
  // "cleared" highlighted green, inactive faded).
  Widget _verifyChip(
    String label,
    bool active,
    bool highlight,
    ColorScheme scheme,
  ) {
    const green = Color(0xFF163A2C);
    // Web parity: active (non-highlight) uses text-primary (dark), not purple.
    final dark = scheme.onSurface;
    Color bg;
    Color border;
    Color fg;
    if (active) {
      if (highlight) {
        bg = green;
        border = green;
        fg = Colors.white;
      } else {
        bg = dark.withValues(alpha: 0.12);
        border = dark.withValues(alpha: 0.25);
        fg = dark;
      }
    } else {
      bg = scheme.onSurface.withValues(alpha: 0.03);
      border = scheme.outlineVariant.withValues(alpha: 0.2);
      fg = scheme.onSurface.withValues(alpha: 0.68);
    }
    return Container(
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: fg,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _buildPulseCalendar(ColorScheme scheme) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.3)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 30,
            offset: const Offset(0, 15),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(LucideIcons.activity, size: 20, color: scheme.onSurface),
              Row(
                children: [
                  IconButton(
                    onPressed: () => setState(
                      () => _month = DateTime(_month.year, _month.month - 1),
                    ),
                    icon: const Icon(LucideIcons.chevronLeft, size: 18),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    DateFormat('MMM yyyy').format(_month).toUpperCase(),
                    style: GoogleFonts.gelasio(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 2,
                    ),
                  ),
                  const SizedBox(width: 12),
                  IconButton(
                    onPressed: () => setState(
                      () => _month = DateTime(_month.year, _month.month + 1),
                    ),
                    icon: const Icon(LucideIcons.chevronRight, size: 18),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 24),
          _calendarGridBoard(scheme),
        ],
      ),
    );
  }

  Widget _calendarGridBoard(ColorScheme scheme) {
    final first = DateTime(_month.year, _month.month, 1);
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final startWeekday = (first.weekday % 7);

    final days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: days
              .map(
                (d) => Text(
                  d,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface.withValues(alpha: 0.62),
                  ),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 16),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            childAspectRatio: 1.2,
          ),
          itemCount: startWeekday + daysInMonth,
          itemBuilder: (context, i) {
            if (i < startWeekday) return const SizedBox.shrink();
            final dayNo = i - startWeekday + 1;
            final day = DateTime(_month.year, _month.month, dayNo);
            final sel =
                _selectedDay != null &&
                _selectedDay!.day == day.day &&
                _selectedDay!.month == day.month;

            return Center(
              child: GestureDetector(
                onTap: () => setState(() => _selectedDay = sel ? null : day),
                child: Text(
                  '$dayNo',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: sel ? FontWeight.w600 : FontWeight.w700,
                    color: sel
                        ? Colors.purple
                        : scheme.onSurface.withValues(alpha: 0.8),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
