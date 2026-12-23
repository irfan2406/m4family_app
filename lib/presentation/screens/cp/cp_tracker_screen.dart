import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/presentation/widgets/m4_filter_dropdown.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/cp_shell_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_tracker_leads_screen.dart';

import 'package:m4_mobile/presentation/widgets/cp_sidebar_menu.dart';
import 'package:m4_mobile/presentation/widgets/shell_back.dart';

/// Web `/cp/tracker` — `GET /api/cp/tracker`, leads for visits, pipeline cards.
class CpTrackerScreen extends ConsumerStatefulWidget {
  const CpTrackerScreen({super.key, this.embeddedInShell = false});

  /// When true (main shell tab), hide back button — matches web bottom-nav UX.
  final bool embeddedInShell;

  @override
  ConsumerState<CpTrackerScreen> createState() => _CpTrackerScreenState();
}

class _CpTrackerScreenState extends ConsumerState<CpTrackerScreen>
    with WidgetsBindingObserver {
  /// This page's tab in the partner shell.
  static const _shellTab = 1;

  List<dynamic> _trackers = [];
  Map<String, dynamic>? _summary;
  List<dynamic> _meetings = [];
  bool _loading = true;
  String _search = '';
  String _statusFilter = 'All';
  DateTime _month = DateTime.now();
  DateTime? _selectedDay;

  // Live refresh: the tracker response carries an ETag; we re-check every ~45s
  // with If-None-Match, so an admin change shows up without reopening the screen
  // (a 304 means nothing changed and costs almost nothing).
  String? _etag;
  Timer? _poll;

  /// Goes up with every load: only the latest one's answer is shown.
  int _run = 0;

  /// Whether a page or menu was covering this one.
  bool _covered = false;

  static const _statuses = [
    'All',
    'Pending',
    'In Progress',
    'Completed',
    'Cancelled',
    'Closed',
  ];

  /// Each status's dot in the filter menu.
  static const _statusColors = <String, Color>{
    'All': Color(0xFF0C312B),
    'Pending': Color(0xFFC9932E),
    'In Progress': Color(0xFF3E7CB1),
    'Completed': Color(0xFF2E7D32),
    'Cancelled': Color(0xFFC65B46),
    // Backend: `?status=Closed` returns only closed deals.
    'Closed': Color(0xFF163A2C),
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    // Cheap ETag re-check while the screen is open (no push signal for leads).
    _poll = Timer.periodic(const Duration(seconds: 45), (_) => _pollTick());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_covered && _tabOpen) _reload();
  }

  // Runs again whenever a page opened on top of this one comes or goes.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final covered = ModalRoute.of(context)?.isCurrent == false;
    final back = _covered && !covered;
    _covered = covered;
    if (back && _tabOpen) _reload();
  }

  bool get _tabOpen =>
      !widget.embeddedInShell ||
      ref.read(cpNavigationIndexProvider) == _shellTab;

  /// Brings the numbers and cards up to date behind what is on screen.
  void _reload() => _load(quiet: true);

  Future<void> _load({bool quiet = false}) async {
    final run = ++_run;
    // Keep any rows already on screen visible while refreshing - showing the
    // blocking spinner every time is what made this feel slow.
    if (_trackers.isEmpty && !quiet) setState(() => _loading = true);
    try {
      final api = ref.read(apiClientProvider);
      final qp = <String, dynamic>{};
      if (_statusFilter != 'All') qp['status'] = _statusFilter;
      final tr = await api.getCpTracker(queryParameters: qp);
      if (!mounted || run != _run) return;
      _etag = tr.headers.value('etag') ?? _etag;
      if (tr.statusCode == 200 && tr.data['status'] == true) {
        final d = tr.data['data'];
        if (d is List) _trackers = List<dynamic>.from(d);
        final s = tr.data['summary'];
        if (s is Map) _summary = Map<String, dynamic>.from(s);
      }
      try {
        final lr = await api.getLeads(queryParameters: {'source': 'cp'});
        if (!mounted || run != _run) return;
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
    if (mounted && run == _run) setState(() => _loading = false);
  }

  /// Cheap periodic re-check: send the last ETag; a 304 means nothing changed
  /// (so we do nothing), a 200 means an admin edit landed → refresh in place.
  Future<void> _pollTick() async {
    if (!mounted || _loading) return;
    final run = _run;
    try {
      final api = ref.read(apiClientProvider);
      final qp = <String, dynamic>{};
      if (_statusFilter != 'All') qp['status'] = _statusFilter;
      final tr = await api.getCpTrackerIfChanged(
        queryParameters: qp,
        etag: _etag,
      );
      if (run != _run) return; // reloaded meanwhile
      if (tr.statusCode == 304) return; // unchanged
      if (tr.statusCode == 200 && tr.data is Map && tr.data['status'] == true) {
        _etag = tr.headers.value('etag') ?? _etag;
        final d = tr.data['data'];
        final s = tr.data['summary'];
        if (!mounted) return;
        setState(() {
          if (d is List) _trackers = List<dynamic>.from(d);
          if (s is Map) _summary = Map<String, dynamic>.from(s);
        });
      }
    } catch (_) {
      // Ignore a failed poll; the next tick retries.
    }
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
    // As a shell tab this page stays mounted, so initState runs once: reload
    // each time the tab opens.
    if (widget.embeddedInShell) {
      ref.listen<int>(cpNavigationIndexProvider, (previous, next) {
        if (next == _shellTab && previous != next) _reload();
      });
    }
    final scheme = Theme.of(context).colorScheme;
    final fmt = NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 0,
    );

    return Scaffold(
      backgroundColor: scheme.surface,
      // As a tab the main screen's menu opens (full height, over the bottom
      // bar); its own would open underneath the bar.
      drawer: widget.embeddedInShell ? null : const CpSidebarMenu(),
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
                  } else if (!ShellBackScope.goBack(context)) {
                    // A tab: back to the page it was opened from.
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
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.center,
              child: Column(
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
            ),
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
            onTap: () => _openCategory(CpLeadCategory.visits),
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
            onTap: () => _openCategory(CpLeadCategory.interested),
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
            onTap: () => _openCategory(CpLeadCategory.notInterested),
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
            onTap: () => _openCategory(CpLeadCategory.closed),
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

  /// Tapping a stat tile opens that category's own page: the leads behind the
  /// count, each of which opens its details.
  void _openCategory(CpLeadCategory category) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CpTrackerLeadsScreen(category: category),
      ),
    );
  }

  Widget _statBox(
    IconData icon,
    String label,
    String value,
    Color iconColor,
    ColorScheme scheme, {
    VoidCallback? onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.3),
            ),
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
              // "NOT INTERESTED") keep the value rows across all four tiles
              // aligned.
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
        ),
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
    // Backend: a deal's closed state lives in `closed` / `leadStatus` — NOT in
    // `status`, which is now the payment stage (a closed deal can still read
    // "Pending" there). So the card shows closure from these fields.
    final isClosed =
        t['closed'] == true ||
        (t['leadStatus']?.toString().toUpperCase() == 'CLOSED');
    // The lead's status is the card's main badge; the payment stage has its
    // own row below.
    final leadStatus = isClosed
        ? 'CLOSED'
        : _val(t['leadStatus'], '').toUpperCase().replaceAll('_', ' ');
    final leadColor =
        CpLeadStatusColors.of(context, leadStatus) ??
        scheme.onSurface.withValues(alpha: 0.68);
    // Verification-lifecycle chips are PAYMENT steps: they light up when the
    // client pays, not when the deal closes.
    final paidPercent = _paidPercent(t);
    final paySettled =
        _payDone(t['paymentFromClient']) || (paidPercent ?? 0) >= 100;
    final payInitiated = _payDone(t['paymentInitiated']);
    // Client's request: a deal paid in full is done. It shows SETTLED and
    // CLEARED, both lit, and no INITIATED step any more.
    final fullyPaid = paySettled && status != 'CANCELLED';
    final payCleared = fullyPaid || _payDone(t['paymentFromDeveloperToCP']);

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
                                  (t['project'] ?? 'PROPERTY')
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
                    // Only a card without a lead status falls back to the
                    // payment stage (as the website does).
                    if (leadStatus.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.only(left: 8),
                        constraints: const BoxConstraints(maxWidth: 150),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: leadColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: leadColor.withValues(alpha: 0.4),
                          ),
                        ),
                        // A long status shrinks instead of pushing the name out.
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (isClosed) ...[
                                Icon(
                                  LucideIcons.checkCircle2,
                                  size: 13,
                                  color: leadColor,
                                ),
                                const SizedBox(width: 5),
                              ],
                              Text(
                                leadStatus,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: leadColor,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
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
                          flex: 3,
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
                          margin: const EdgeInsets.symmetric(horizontal: 10),
                          color: scheme.outlineVariant.withValues(alpha: 0.25),
                        ),
                        // The wider side: "CLOSED ON  DEC 15, 2026" is the
                        // longest row on the card.
                        Expanded(
                          flex: 4,
                          child: _infoCol(
                            'FINANCIAL PULSE',
                            const Color(0xFF163A2C),
                            [
                              ('VISITS', _val(t['visits'], '0')),
                              (
                                'PAYMENT',
                                _paymentLabel(t, paidPercent, paySettled),
                              ),
                              if (isClosed)
                                ('CLOSED ON', _fmtDate(t['closedAt'])),
                            ],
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
                // 3 chips (Settled / Initiated / Cleared), 2 once fully paid.
                Row(
                  children: [
                    Expanded(
                      child: _verifyChip('SETTLED', paySettled, false, scheme),
                    ),
                    if (!fullyPaid) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: _verifyChip(
                          'INITIATED',
                          payInitiated,
                          false,
                          scheme,
                        ),
                      ),
                    ],
                    const SizedBox(width: 8),
                    Expanded(
                      child: _verifyChip('CLEARED', payCleared, true, scheme),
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

  // How much of the price the client has paid, 0-100; null when the backend
  // sends no figure.
  int? _paidPercent(dynamic t) =>
      num.tryParse('${t['paymentProgress']}')?.round().clamp(0, 100);

  // What the client has paid. `status` is the stage of the whole deal: it stays
  // "In Progress" until the partner's commission is paid out, also when the
  // client has paid everything. So it is only shown without a paid figure.
  String _paymentLabel(dynamic t, int? percent, bool settled) {
    final status = _val(t['status'], 'PENDING');
    if (status.toUpperCase() == 'CANCELLED') return status;
    if (settled) return '100% PAID';
    return percent == null ? status : '$percent% PAID';
  }

  // A payment step counts as done when the backend marks it Yes / Received
  // (the client's payment) / Settled (the partner's commission) / Completed /
  // Cleared / Paid, or a numeric progress reaches 100. Anything else (Pending,
  // No, blank, 0) is still outstanding.
  bool _payDone(dynamic v) {
    if (v is bool) return v;
    if (v is num) return v >= 100;
    final s = v?.toString().trim().toLowerCase() ?? '';
    return s == 'yes' ||
        s == 'true' ||
        s == 'completed' ||
        s == 'complete' ||
        s == 'received' ||
        s == 'settled' ||
        s == 'cleared' ||
        s == 'paid' ||
        s == 'done' ||
        s == 'success';
  }

  // Formats an ISO date (e.g. closedAt) as "Dec 12, 2026", or "—" when absent.
  String _fmtDate(dynamic v) {
    if (v == null) return '—';
    final dt = DateTime.tryParse(v.toString());
    if (dt == null) return '—';
    return DateFormat('MMM d, y').format(dt.toLocal());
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
    final titleStyle = GoogleFonts.inter(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: titleColor.withValues(alpha: 0.82),
      letterSpacing: 1.2,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            // Empty, full size: keeps the line's height when the title has to
            // shrink, so the rows of both columns stay level.
            Text('', style: titleStyle),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(title, style: titleStyle),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ...rows.map(
          (r) => Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.$1,
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: scheme.onSurface.withValues(alpha: 0.62),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(child: _infoValue(r.$2.toUpperCase(), scheme)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // A row's value, in the room its label leaves: several words wrap, a single
  // long word ("COMPLETED") shrinks, so neither can run out of the card.
  Widget _infoValue(String value, ColorScheme scheme) {
    final text = Text(
      value,
      textAlign: TextAlign.right,
      style: GoogleFonts.inter(
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        color: scheme.onSurface.withValues(alpha: 0.92),
      ),
    );
    if (value.contains(' ')) return text;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: text,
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
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => setState(
                          () =>
                              _month = DateTime(_month.year, _month.month - 1),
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
                          () =>
                              _month = DateTime(_month.year, _month.month + 1),
                        ),
                        icon: const Icon(LucideIcons.chevronRight, size: 18),
                      ),
                    ],
                  ),
                ),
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
