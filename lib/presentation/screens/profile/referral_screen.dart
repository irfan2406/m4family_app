import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/utils/api_error.dart';
import 'package:m4_mobile/core/utils/validators.dart';
import 'package:m4_mobile/presentation/widgets/top_toast.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:flutter/services.dart';
import 'package:m4_mobile/presentation/screens/profile/referral_redeem_screen.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';
import 'package:m4_mobile/presentation/widgets/ios/ios_sheets.dart';
import 'package:m4_mobile/presentation/widgets/min_tap_area.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';
import 'package:m4_mobile/core/utils/points_history.dart';
import 'package:m4_mobile/presentation/providers/rewards_wallet_provider.dart';
import 'package:m4_mobile/presentation/screens/profile/points_history_screen.dart';
import 'package:m4_mobile/presentation/widgets/points_history_tile.dart';

class ReferralScreen extends ConsumerStatefulWidget {
  const ReferralScreen({super.key, this.initialFilter});

  /// 'closed' opens on the CLOSED tile (from a "Your referral has booked"
  /// push); 'active' on REFERRALS; anything else shows the normal page.
  final String? initialFilter;

  @override
  ConsumerState<ReferralScreen> createState() => _ReferralScreenState();
}

class _ReferralScreenState extends ConsumerState<ReferralScreen> {
  // Same closed-set the investor referral screens use, so all portals agree
  // on what "CLOSED" means. REWARDED is the terminal state the admin moves a
  // referral to after assigning points; CREDITED is its legacy name.
  static const _closedStatuses = {
    'CLOSED',
    'CREDITED',
    'REWARDED',
    'BOOKING_DONE',
    'Booked',
  };

  // The humanised stage labels /api/referrals/history sends. "Referred" and
  // "In discussion" are still open; everything from booking onwards (including
  // a referral the lead did not take up) is closed / terminal.
  static const _closedLabels = {
    'booked',
    'customer account made',
    'rewarded',
    'not taken up',
  };

  bool _isLoading = true;
  double _walletBalance = 0;
  String _referralCode = '';
  List<dynamic> _referrals = [];
  List<dynamic> _history = [];

  /// Rewards asked for (/api/rewards/redemptions), with the admin's answer.
  List<dynamic> _redemptions = [];

  /// Every points line from GET /api/rewards/transactions. The dashboard's
  /// [_history] has only the latest 10 (backend, 24 Dec 2026); it is shown
  /// until this answers, and kept if it fails.
  List<dynamic>? _allTransactions;

  /// POINT HISTORY lines: the transactions with [_redemptions] folded in.
  List<PointsEntry> _entries = const [];

  List<PointsEntry> _buildEntries() => PointsHistory.build(
    transactions: _allTransactions ?? _history,
    redemptions: _redemptions,
  );

  /// POINTS: the reward wallet's availablePoints (what can be redeemed),
  /// with the dashboard's figure until it answers or if it fails.
  double get _points =>
      ref.read(rewardsWalletPointsProvider).valueOrNull?.toDouble() ??
      _walletBalance;

  /// Summary totals from /api/referrals/history (`total/booked/rewarded/
  /// points`). Null until the endpoint answers; the strip then falls back to
  /// values derived from the rows.
  Map<String, dynamic>? _summary;

  /// Which stat tile is selected: 'active', 'closed', or null for all.
  /// Drives the pipeline list below, so the tile that shows a count also
  /// shows the leads behind it.
  String? _statFilter;
  final _pipelineKey = GlobalKey();
  final _historyKey = GlobalKey();

  /// The leads the pipeline shows for the current tile selection.
  List<dynamic> get _pipelineLeads {
    switch (_statFilter) {
      case 'active':
        return _activeReferrals;
      case 'closed':
        return _referrals.where(_isClosed).toList();
      default:
        return _referrals;
    }
  }

  void _selectStat(String? filter, GlobalKey target) {
    setState(() => _statFilter = _statFilter == filter ? null : filter);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = target.currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
        alignment: 0.05,
      );
    });
  }

  // Raw machine stage (new rows carry `stage`, older dashboard rows `status`).
  String _stageOf(dynamic r) =>
      (r is Map ? (r['stage'] ?? r['status']) : null)?.toString() ?? '';
  // Humanised label exactly as /history sends it (may be absent on old rows).
  String _labelOf(dynamic r) => (r is Map ? r['label'] : null)?.toString() ?? '';

  bool _isClosed(dynamic r) {
    final label = _labelOf(r).trim().toLowerCase();
    if (label.isNotEmpty && _closedLabels.contains(label)) return true;
    final stage = _stageOf(r);
    if (_closedStatuses.contains(stage)) return true;
    return _closedLabels.contains(stage.trim().toLowerCase());
  }

  // Referral points are assigned by the admin only, so a referral has
  // actually paid out only once it reached REWARDED (or the legacy CREDITED).
  bool _isRewarded(dynamic r) {
    if (_labelOf(r).trim().toLowerCase() == 'rewarded') return true;
    final s = _stageOf(r);
    return s == 'REWARDED' || s == 'CREDITED' ||
        s.trim().toLowerCase() == 'rewarded';
  }

  // Booked — the same test the strip's BOOKED count falls back to.
  bool _isBooked(dynamic r) =>
      _labelOf(r).trim().toLowerCase() == 'booked' ||
      _stageOf(r) == 'Booked' ||
      _stageOf(r) == 'BOOKING_DONE';

  // ─── Row display accessors (new /history fields, old keys as fallback) ──
  String _nameOf(dynamic r) =>
      (r is Map ? (r['name'] ?? r['referralName'] ?? r['clientName']) : null)
          ?.toString() ??
      'REFERRAL LEAD';
  String _phoneOf(dynamic r) =>
      (r is Map ? (r['phone'] ?? r['referralPhone'] ?? r['mobile']) : null)
          ?.toString() ??
      '';
  String _projectOf(dynamic r) {
    if (r is! Map) return 'GENERAL SELECTION';
    final pid = r['projectId'];
    final proj =
        r['project'] ??
        r['projectName'] ??
        (pid is Map ? (pid['title'] ?? pid['name']) : null);
    final s = proj?.toString();
    return (s == null || s.isEmpty) ? 'GENERAL SELECTION' : s;
  }

  num _pointsOf(dynamic r) {
    if (r is! Map) return 0;
    final v = r['points'] ?? r['pointsEarned'] ?? r['pointsAwarded'] ?? 0;
    return v is num ? v : (num.tryParse(v.toString()) ?? 0);
  }

  DateTime? _dateOf(dynamic r) {
    if (r is! Map) return null;
    final raw = r['date'] ?? r['createdAt'] ?? r['referredOn'];
    if (raw == null) return null;
    return DateTime.tryParse(raw.toString());
  }

  /// The label shown on the chip, exactly as the server sends it — e.g.
  /// "In discussion", "Customer account made". Only falls back to a computed
  /// label when the row carries no `label` (older dashboard rows), so nothing
  /// regresses for data that predates /history.
  String _displayLabel(dynamic r) {
    final label = _labelOf(r).trim();
    if (label.isNotEmpty) return label;
    if (_isRewarded(r)) return 'Rewarded';
    final stage = _stageOf(r).trim();
    return stage.isEmpty ? 'Pending' : stage;
  }

  List<dynamic> get _activeReferrals =>
      _referrals.where((r) => !_isClosed(r)).toList();
  int get _closedCount => _referrals.where(_isClosed).length;

  @override
  void initState() {
    super.initState();
    if (widget.initialFilter == 'closed' || widget.initialFilter == 'active') {
      _statFilter = widget.initialFilter;
    }
    _fetchReferralData();
  }

  /// After the first load, bring the chosen list into view (once).
  bool _scrolledToInitial = false;
  void _showInitialFilter() {
    if (_scrolledToInitial || _statFilter == null) return;
    _scrolledToInitial = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _pipelineKey.currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
    });
  }

  Future<void> _fetchReferralData() async {
    _refreshWallet();
    // Started first and not waited for: the page shows without them.
    final redemptions = _loadRedemptions();
    final transactions = _loadAllTransactions();
    try {
      final apiClient = ref.read(apiClientProvider);
      final user = ref.read(authProvider).user;

      final response = await apiClient.getReferralDashboard();
      if (response.data['status'] == true) {
        final data = response.data['data'];
        // The dashboard's balance and latest 10 points lines stand in until
        // the reward wallet and /api/rewards/transactions answer. Its
        // referral list is kept only as a fallback — /history below replaces
        // it with the full set when it answers.
        _walletBalance = double.tryParse(data['walletBalance'].toString()) ?? 0;
        _referrals = data['activeReferrals'] ?? [];
        _history = data['transactions'] ?? [];
        // Debug-only: names the keys a transaction actually carries, so the
        // points field can be confirmed from logcat if a row still reads 0.
        if (kDebugMode && _history.isNotEmpty && _history.first is Map) {
          debugPrint('M4 txn keys: ${(_history.first as Map).keys.join(', ')}');
        }
      } else {
        // Not loyaltyPoints: a separate number that cannot be redeemed.
        _walletBalance = 0;
        _referrals = [];
        _history = [];
      }

      // Full referral history: every referral (not just the dashboard's few)
      // plus the summary. Isolated in its own try so a /history failure leaves
      // the dashboard-driven screen above fully intact.
      try {
        final hist = await apiClient.getReferralHistory();
        if (hist.data is Map && hist.data['status'] == true) {
          final hd = hist.data['data'];
          final rows = hd is List
              ? hd
              : (hd is Map
                    ? (hd['referrals'] ?? hd['history'] ?? hd['items'])
                    : null);
          if (rows is List) _referrals = rows;
          final summary =
              (hd is Map ? hd['summary'] : null) ?? hist.data['summary'];
          if (summary is Map) _summary = Map<String, dynamic>.from(summary);
        }
      } catch (_) {
        // Keep the dashboard referral list already set above.
      }

      _entries = _buildEntries();

      _referralCode = user?['referralCode'] ?? 'M4-GEN-001';
      if (mounted) setState(() => _isLoading = false);
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
    if (mounted) _showInitialFilter();
    await Future.wait([redemptions, transactions]);
  }

  /// Reads the wallet balance again (after a redemption too). Skipped when no
  /// copy exists yet: this page's first build reads it then. Not done right
  /// away, as this also runs while the page starts.
  void _refreshWallet() {
    if (!ref.exists(rewardsWalletPointsProvider)) return;
    Future.microtask(() {
      if (mounted) ref.invalidate(rewardsWalletPointsProvider);
    });
  }

  /// The full point history; the page does not wait for it.
  Future<void> _loadAllTransactions() async {
    try {
      final res = await ref.read(apiClientProvider).getRewardTransactions();
      if (res.data is! Map || res.data['status'] != true) return;
      _allTransactions = PointsHistory.listFrom(res.data);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    setState(() => _entries = _buildEntries());
  }

  /// What each redemption was for and whether the admin approved it. The
  /// page does not wait for it; the history is rebuilt when it lands. On a
  /// failure the plain points lines stay.
  Future<void> _loadRedemptions() async {
    try {
      final red = await ref.read(apiClientProvider).getRedemptions();
      if (red.data is! Map || red.data['status'] != true) return;
      _redemptions = PointsHistory.listFrom(red.data);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    setState(() => _entries = _buildEntries());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    // Rebuilds with the wallet balance when it answers ([_points]).
    ref.watch(rewardsWalletPointsProvider);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        // Edge-to-edge: content runs under the gesture bar so scrolling fills
        // the screen. Trailing padding keeps the last item reachable.
        bottom: false,
        child: Column(
          children: [
            _buildHeader(),
            Expanded(
              child: _isLoading
                  ? Center(
                      child: CircularProgressIndicator.adaptive(
                        valueColor: AlwaysStoppedAnimation<Color>(
                          colorScheme.primary,
                        ),
                        strokeWidth: 2,
                      ),
                    )
                  : RefreshIndicator.adaptive(
                      onRefresh: _fetchReferralData,
                      color: colorScheme.primary,
                      backgroundColor: theme.cardColor,
                      child: SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 12),
                            // Web parity: identity code card, then the three
                            // stat tiles, then a standalone redeem button.
                            _buildCodeCard(),
                            const SizedBox(height: 16),
                            _buildStatsRow(),
                            const SizedBox(height: 20),
                            _buildRedeemButton(),
                            const SizedBox(height: 20),
                            _buildActionGrid(),
                            const SizedBox(height: 24),
                            _buildSummaryStrip(),
                            Container(
                              key: _pipelineKey,
                              child: _buildSectionHeader(
                                _statFilter == 'closed'
                                    ? 'CLOSED REFERRALS'
                                    : 'ACTIVE PIPELINE',
                                LucideIcons.trendingUp,
                              ),
                            ),
                            const SizedBox(height: 12),
                            _buildLeadsPipeline(),
                            const SizedBox(height: 24),
                            Container(
                              key: _historyKey,
                              child: _buildSectionHeader(
                                'POINT HISTORY',
                                LucideIcons.history,
                                // SEE MORE opens every line on its own page.
                                trailing: _entries.isEmpty
                                    ? null
                                    : PointsSeeMoreLink(
                                        ink: Theme.of(context)
                                            .colorScheme
                                            .onSurface,
                                        onTap: _openPointsHistory,
                                      ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            _buildHistoryList(),
                            const SizedBox(height: 32),
                          ],
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final foreground = Theme.of(context).colorScheme.onSurface;
    return Padding(
      // 13 + the back button's 48dp tap area = the old 20 + 34 + 20 - 14.
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 13),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            // Shifted back by the extra tap area so the circle stays put.
            child: Transform.translate(
              offset: const Offset(-7, 0),
              child: MinTapArea(
                label: 'Back',
                onTap: () => Navigator.pop(context),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: foreground.withOpacity(0.05),
                    shape: BoxShape.circle,
                    border: Border.all(color: foreground.withOpacity(0.1)),
                  ),
                  child: Icon(
                    LucideIcons.chevronLeft,
                    color: foreground,
                    size: 16,
                  ),
                ),
              ),
            ),
          ),
          Text(
            'REWARDS HUB',
            style: GoogleFonts.gelasio(
              color: foreground,
              fontSize: 14,
              fontWeight: FontWeight.w700,
              letterSpacing: 2,
            ),
          ),
        ],
      ),
    );
  }

  // ── Referral identity code (web parity) ──────────────────────────────
  Widget _buildCodeCard() {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final fg = theme.colorScheme.onSurface;
    final card = isDark
        ? Colors.white.withOpacity(0.03)
        : const Color(0xFFF4EFE3);
    final border = isDark
        ? Colors.white.withOpacity(0.08)
        : const Color(0xFF0C312B).withOpacity(0.06);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 24),
      decoration: BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: border),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0C312B).withOpacity(isDark ? 0.2 : 0.05),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        children: [
          Text(
            'MY REFERRAL IDENTITY CODE',
            style: GoogleFonts.gelasio(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 2,
              color: fg.withOpacity(0.75),
            ),
          ),
          const SizedBox(height: 16),
          Container(
            // The copy button's 48dp tap area fills the height (the old 12
            // above and below) and the right edge (the old 12 gap + 20 - 4).
            padding: const EdgeInsets.only(left: 20, right: 4),
            decoration: BoxDecoration(
              color: fg.withOpacity(0.04),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    _referralCode.isEmpty ? 'N/A' : _referralCode,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.gelasio(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 3,
                      color: fg,
                    ),
                  ),
                ),
                MinTapArea(
                  label: 'Copy referral code',
                  onTap: () {
                    if (_referralCode.isEmpty) return;
                    Clipboard.setData(ClipboardData(text: _referralCode));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        backgroundColor: Color(0xFF163A2C),
                        content: Text('Referral code copied to clipboard!'),
                      ),
                    );
                  },
                  child: Icon(
                    LucideIcons.copy,
                    size: 16,
                    color: fg.withOpacity(0.75),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── POINTS / REFERRALS / CLOSED (web parity) ─────────────────────────
  Widget _buildStatsRow() {
    return Row(
      children: [
        Expanded(
          child: _statCard(
            'POINTS',
            NumberFormat('#,###').format(_points),
            // POINTS is not a pipeline filter: it clears any selection
            // and jumps to the transactions the balance came from.
            onTap: () => _selectStat(null, _historyKey),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _statCard(
            'REFERRALS',
            _activeReferrals.length.toString(),
            onTap: () => _selectStat('active', _pipelineKey),
            selected: _statFilter == 'active',
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _statCard(
            'CLOSED',
            _closedCount.toString(),
            onTap: () => _selectStat('closed', _pipelineKey),
            selected: _statFilter == 'closed',
          ),
        ),
      ],
    );
  }

  Widget _statCard(
    String label,
    String value, {
    VoidCallback? onTap,
    bool selected = false,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final fg = theme.colorScheme.onSurface;
    final card = isDark
        ? Colors.white.withOpacity(0.03)
        : const Color(0xFFF4EFE3);
    // A selected tile carries a solid outline so it is obvious which count
    // the list below is showing.
    final border = selected
        ? fg.withOpacity(0.45)
        : isDark
        ? Colors.white.withOpacity(0.08)
        : const Color(0xFF0C312B).withOpacity(0.06);

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 8),
        decoration: BoxDecoration(
          color: card,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: border),
        ),
        child: Column(
          children: [
            // Shrinks rather than cutting ("REFERRA…" on a 360dp phone).
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: GoogleFonts.gelasio(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.5,
                  color: fg.withOpacity(0.75),
                ),
              ),
            ),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: GoogleFonts.gelasio(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: fg,
                  height: 1,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Redeem action (web parity: full-width dark pill with gift icon) ──
  Widget _buildRedeemButton() {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final fill = isDark ? const Color(0xFF1C4535) : const Color(0xFF0C312B);
    const onFill = Color(0xFFF4EFE3);

    return GestureDetector(
      onTap: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => ReferralRedeemScreen(walletBalance: _points),
          ),
        );
        // The balance and the history change after a redemption.
        if (mounted) _fetchReferralData();
      },
      child: Container(
        width: double.infinity,
        height: 56,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: fill.withOpacity(0.35),
              blurRadius: 15,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              'REDEEM POINTS',
              style: GoogleFonts.gelasio(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 2,
                color: onFill,
              ),
            ),
            const SizedBox(width: 12),
            const Icon(LucideIcons.gift, size: 18, color: onFill),
          ],
        ),
      ),
    );
  }

  Widget _buildActionGrid() {
    return Row(
      children: [
        Expanded(
          child: _buildActionCard(
            'REFER FRIEND',
            LucideIcons.users,
            _showReferralForm,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: _buildActionCard('SHARE APP', LucideIcons.share2, () {
            Clipboard.setData(ClipboardData(text: _referralCode));
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                backgroundColor: Color(0xFF163A2C),
                content: Text('App link & code copied!'),
              ),
            );
          }),
        ),
      ],
    );
  }

  Widget _buildActionCard(String label, IconData icon, VoidCallback onTap) {
    final theme = Theme.of(context);
    final foreground = theme.colorScheme.onSurface;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 120,
        decoration: BoxDecoration(
          color: theme.cardColor.withOpacity(0.4),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: foreground.withOpacity(0.05)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: theme.colorScheme.primary, size: 24),
            const SizedBox(height: 12),
            Text(
              label,
              style: GoogleFonts.inter(
                color: foreground.withOpacity(0.72),
                fontSize: 10,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// [trailing], when given, takes the place of the faint icon on the right.
  Widget _buildSectionHeader(String title, IconData icon, {Widget? trailing}) {
    final foreground = Theme.of(context).colorScheme.onSurface;
    return Row(
      children: [
        Text(
          title,
          style: GoogleFonts.gelasio(
            color: foreground.withOpacity(0.72),
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.5,
          ),
        ),
        const Spacer(),
        trailing ?? Icon(icon, color: foreground.withOpacity(0.1), size: 14),
      ],
    );
  }

  /// The POINT HISTORY page (every line); this page reloads on return.
  Future<void> _openPointsHistory() =>
      _openPage(PointsHistoryScreen.customerPath);

  /// Opens [path] on top of this page, which reloads when the user is back.
  Future<void> _openPage(String path) async {
    await context.push(path);
    if (mounted) _fetchReferralData();
  }

  // ── Referral-history summary (Total / Booked / Rewarded / Points) ──
  // A compact strip above the pipeline list. Values come from /history's
  // summary; each falls back to a row-derived count so the strip still reads
  // sensibly when a key is absent or /history is unavailable.
  Widget _buildSummaryStrip() {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final fg = theme.colorScheme.onSurface;
    final card = isDark
        ? Colors.white.withOpacity(0.03)
        : const Color(0xFFF4EFE3);
    final border = isDark
        ? Colors.white.withOpacity(0.08)
        : const Color(0xFF0C312B).withOpacity(0.06);

    final bookedFallback = _referrals.where(_isBooked).length;
    final rewardedFallback = _referrals.where(_isRewarded).length;

    // [label, value, page it opens]. Each count opens its own page:
    // TOTAL / BOOKED / REWARDED that list of referrals, POINTS the POINT
    // HISTORY page.
    final items = <List<String>>[
      [
        'TOTAL',
        _summaryVal('total', _referrals.length),
        '/profile/referral/all',
      ],
      [
        'BOOKED',
        _summaryVal('booked', bookedFallback),
        '/profile/referral/booked',
      ],
      [
        'REWARDED',
        _summaryVal('rewarded', rewardedFallback),
        '/profile/referral/rewarded',
      ],
      [
        'POINTS',
        _summaryVal('points', _points.round()),
        PointsHistoryScreen.customerPath,
      ],
    ];

    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      // 8 here + 8 inside each cell = the old 16, so the strip looks the same
      // while a cell's tap area runs the strip's full height.
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
      decoration: BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0)
              Container(width: 1, height: 28, color: fg.withOpacity(0.08)),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _openPage(items[i][2]),
                child: Semantics(
                  button: true,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            items[i][1],
                            style: GoogleFonts.gelasio(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: fg,
                              height: 1,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          items[i][0],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.gelasio(
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.2,
                            color: fg.withOpacity(0.6),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _summaryVal(String key, num fallback) {
    final s = _summary;
    final v = s == null ? null : s[key];
    final n = v is num ? v : (v != null ? num.tryParse(v.toString()) : null);
    return NumberFormat('#,###').format(n ?? fallback);
  }

  Widget _buildLeadsPipeline() {
    final leads = _pipelineLeads;
    if (leads.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 40),
          child: Text(
            'NO ACTIVE LEADS',
            style: GoogleFonts.gelasio(
              color: Theme.of(context).colorScheme.onSurface.withOpacity(0.72),
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 2,
            ),
          ),
        ),
      );
    }

    return Column(children: leads.map((lead) => _buildLeadCard(lead)).toList());
  }

  Widget _buildLeadCard(dynamic lead) {
    final name = _nameOf(lead);
    final project = _projectOf(lead);
    final phone = _phoneOf(lead);
    final points = _pointsOf(lead);
    final date = _dateOf(lead);
    // The label exactly as the server sends it (e.g. "In discussion"). Never
    // upper-cased — the spec requires it verbatim, identical across portals.
    final label = _displayLabel(lead);
    // The admin assigns points after a referral closes, so a closed lead that
    // is not rewarded yet has earned nothing — its estimate must not read as
    // credited points.
    final rewarded = _isRewarded(lead);
    final rewardPending = _isClosed(lead) && !rewarded;

    final theme = Theme.of(context);
    final foreground = theme.colorScheme.onSurface;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: theme.cardColor.withOpacity(0.4),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: foreground.withOpacity(0.05)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name.toString().toUpperCase(),
                        style: GoogleFonts.inter(
                          color: foreground,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        project.toString().toUpperCase(),
                        style: GoogleFonts.inter(
                          color: foreground.withOpacity(0.72),
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                      if (phone.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(
                              LucideIcons.phone,
                              size: 10,
                              color: foreground.withOpacity(0.5),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              phone,
                              style: GoogleFonts.inter(
                                color: foreground.withOpacity(0.6),
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    // Rewarded referrals get a distinct green chip (CREDITED
                    // normalises to the same label); everything else keeps the
                    // primary-tinted chip.
                    color: rewarded
                        ? const Color(0xFF163A2C).withValues(alpha: 0.08)
                        : theme.colorScheme.primary.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: rewarded
                          ? const Color(0xFF163A2C).withValues(alpha: 0.25)
                          : theme.colorScheme.primary.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Text(
                    label,
                    style: GoogleFonts.inter(
                      color: rewarded
                          ? const Color(0xFF163A2C)
                          : theme.colorScheme.primary,
                      fontSize: 9,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              border: Border.all(color: foreground.withOpacity(0.05)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  // The referral date when the row carries one, else the
                  // original "EST. REWARD" caption so older rows are unchanged.
                  date != null
                      ? DateFormat('dd MMM yyyy').format(date).toUpperCase()
                      : 'EST. REWARD',
                  style: GoogleFonts.inter(
                    color: rewardPending
                        ? foreground.withValues(alpha: 0.4)
                        : foreground.withValues(alpha: 0.72),
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1,
                  ),
                ),
                Text(
                  // Closed-but-not-rewarded leads show a muted placeholder
                  // instead of the estimate — open leads keep the estimate.
                  rewardPending
                      ? 'REWARD PENDING'
                      : '${NumberFormat('#,###').format(points)} PTS',
                  style: GoogleFonts.inter(
                    // Was the gold accent — plain green ink, matching the rest
                    // of the palette.
                    color: rewardPending
                        ? foreground.withValues(alpha: 0.4)
                        : foreground,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryList() {
    if (_entries.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 40),
          child: Text(
            'NO RECENT HISTORY',
            style: GoogleFonts.gelasio(
              color: Theme.of(context).colorScheme.onSurface.withOpacity(0.72),
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 2,
            ),
          ),
        ),
      );
    }

    // The latest few here; every line is on the POINT HISTORY page (SEE MORE
    // on the right of the section title).
    return Column(
      children: [
        for (final e in _entries.take(PointsHistory.previewCount))
          PointsHistoryTile(entry: e, investor: false),
      ],
    );
  }

  void _showReferralForm() {
    final nameController = TextEditingController();
    final phoneController = TextEditingController();
    final emailController = TextEditingController();
    String selectedProjectName = '';
    String selectedProjectId = '';
    bool isProjectDropdownOpen = false;
    bool isLoading = false;

    showM4Sheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final theme = Theme.of(context);
            final foreground = theme.colorScheme.onSurface;
            return Container(
              padding: EdgeInsets.only(
                left: 32,
                right: 32,
                top: 40,
                // + the phone's Back / Home / Recent bar, so the submit
                // button is never under it.
                bottom:
                    MediaQuery.of(context).viewInsets.bottom +
                    40 +
                    MediaQuery.paddingOf(context).bottom,
              ),
              decoration: BoxDecoration(
                color: theme.scaffoldBackgroundColor,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(40),
                ),
                border: Border.all(color: foreground.withOpacity(0.1)),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'REFER FRIEND',
                      style: GoogleFonts.gelasio(
                        color: foreground,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'ADD TO YOUR SUCCESS MATRIX',
                      style: GoogleFonts.gelasio(
                        color: foreground.withOpacity(0.72),
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 3,
                      ),
                    ),
                    const SizedBox(height: 48),

                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'SELECT PROPERTY',
                          style: GoogleFonts.inter(
                            color: foreground.withOpacity(0.72),
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1,
                          ),
                        ),
                        const SizedBox(height: 8),
                        GestureDetector(
                          onTap: () => setModalState(
                            () =>
                                isProjectDropdownOpen = !isProjectDropdownOpen,
                          ),
                          child: Container(
                            height: 56,
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            decoration: BoxDecoration(
                              color: foreground.withOpacity(0.05),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: foreground.withOpacity(0.1),
                              ),
                            ),
                            child: Row(
                              children: [
                                Text(
                                  selectedProjectName.isEmpty
                                      ? 'CHOOSE PROPERTY'
                                      : selectedProjectName.toUpperCase(),
                                  style: GoogleFonts.inter(
                                    color: selectedProjectName.isEmpty
                                        ? foreground.withOpacity(0.72)
                                        : foreground,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const Spacer(),
                                Icon(
                                  isProjectDropdownOpen
                                      ? LucideIcons.chevronUp
                                      : LucideIcons.chevronDown,
                                  color: foreground.withOpacity(0.4),
                                  size: 16,
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (isProjectDropdownOpen) ...[
                          const SizedBox(height: 4),
                          Container(
                            constraints: const BoxConstraints(maxHeight: 200),
                            decoration: BoxDecoration(
                              color: theme.cardColor,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: foreground.withOpacity(0.05),
                              ),
                            ),
                            child: Consumer(
                              builder: (context, ref, child) {
                                final projectsAsync = ref.watch(
                                  projectsProvider,
                                );
                                return projectsAsync.when(
                                  data: (projects) {
                                    if (projects.isEmpty) {
                                      return Center(
                                        child: Padding(
                                          padding: const EdgeInsets.all(20),
                                          child: Text(
                                            'No properties available',
                                            style: TextStyle(
                                              color: foreground.withOpacity(
                                                0.72,
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                    }
                                    return SingleChildScrollView(
                                      child: Column(
                                        children: projects.map((p) {
                                          final name =
                                              p['title'] ??
                                              p['name'] ??
                                              'UNKNOWN PROPERTY';
                                          final isSelected =
                                              selectedProjectId == p['_id'];
                                          return GestureDetector(
                                            onTap: () => setModalState(() {
                                              selectedProjectName = name;
                                              selectedProjectId =
                                                  p['_id'] ?? '';
                                              isProjectDropdownOpen = false;
                                            }),
                                            child: Container(
                                              width: double.infinity,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 20,
                                                    vertical: 16,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: isSelected
                                                    ? theme.colorScheme.primary
                                                          .withOpacity(0.1)
                                                    : Colors.transparent,
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                              child: Text(
                                                name.toString().toUpperCase(),
                                                style: GoogleFonts.inter(
                                                  color: isSelected
                                                      ? theme
                                                            .colorScheme
                                                            .primary
                                                      : foreground.withOpacity(
                                                          0.6,
                                                        ),
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          );
                                        }).toList(),
                                      ),
                                    );
                                  },
                                  loading: () => Center(
                                    child: Padding(
                                      padding: const EdgeInsets.all(20),
                                      child: CircularProgressIndicator.adaptive(
                                        strokeWidth: 2,
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                              foreground,
                                            ),
                                      ),
                                    ),
                                  ),
                                  error: (e, s) => const Padding(
                                    padding: EdgeInsets.all(20),
                                    child: Text(
                                      'Failed to load properties',
                                      style: TextStyle(color: Colors.red),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ],
                    ),

                    const SizedBox(height: 24),
                    _buildInputField(
                      'FRIEND NAME',
                      'Enter Full Name',
                      nameController,
                    ),
                    const SizedBox(height: 24),
                    _buildInputField(
                      'MOBILE NUMBER',
                      'Enter Mobile Number',
                      phoneController,
                      isPhone: true,
                    ),
                    const SizedBox(height: 24),
                    // Web parity: the web form carries an optional email.
                    _buildInputField(
                      'EMAIL (OPTIONAL)',
                      'Enter Email Address',
                      emailController,
                      isEmail: true,
                    ),
                    const SizedBox(height: 48),

                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: isLoading
                          ? null
                          : () async {
                              final email = emailController.text.trim();
                              final vErr =
                                  Validators.nameError(
                                    nameController.text,
                                    field: 'friend name',
                                  ) ??
                                  Validators.phoneError(phoneController.text) ??
                                  // Optional: only validated when filled in.
                                  (email.isEmpty
                                      ? null
                                      : Validators.emailError(email));
                              // Above the sheet — a SnackBar here was drawn
                              // behind it, so the user saw nothing.
                              if (selectedProjectName.isEmpty) {
                                showTopToast(
                                  context,
                                  'Please select a property.',
                                );
                                return;
                              }
                              if (vErr != null) {
                                showTopToast(context, vErr);
                                return;
                              }
                              setModalState(() => isLoading = true);
                              try {
                                final apiClient = ref.read(apiClientProvider);
                                final response = await apiClient.submitReferral({
                                  // projectId, like the CP and investor forms
                                  // — the server keys off the ObjectId, not the
                                  // title. projectName is kept alongside it.
                                  'projectId': selectedProjectId,
                                  'projectName': selectedProjectName,
                                  'referralName': nameController.text.trim(),
                                  'referralPhone': phoneController.text.trim(),
                                  // Same key the investor referral form posts.
                                  if (email.isNotEmpty) 'referralEmail': email,
                                });

                                // Only the server's own confirmation counts:
                                // a 200 that says status:false is a refusal,
                                // not a recorded referral.
                                if (response.data is Map &&
                                    response.data['status'] == true) {
                                  if (mounted) {
                                    Navigator.pop(context);
                                    _fetchReferralData();
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Referral recorded successfully!',
                                        ),
                                        backgroundColor: Colors.green,
                                      ),
                                    );
                                  }
                                } else {
                                  if (mounted) {
                                    // The sheet stays open: show it above.
                                    showTopToast(
                                      context,
                                      (response.data is Map
                                              ? response.data['message']
                                                    ?.toString()
                                              : null) ??
                                          'Submission failed.',
                                    );
                                  }
                                }
                              } catch (e) {
                                if (mounted) {
                                  showTopToast(
                                    context,
                                    friendlyApiError(
                                      e,
                                      fallback:
                                          'Submission error. Check your connection.',
                                    ),
                                  );
                                }
                              } finally {
                                if (mounted)
                                  setModalState(() => isLoading = false);
                              }
                            },
                      child: Container(
                        width: double.infinity,
                        height: 64,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.onSurface,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color: theme.colorScheme.onSurface.withOpacity(
                                0.2,
                              ),
                              blurRadius: 20,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        alignment: Alignment.center,
                        child: isLoading
                            ? CircularProgressIndicator.adaptive(
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  theme.colorScheme.surface,
                                ),
                                strokeWidth: 2,
                              )
                            : Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    'SUBMIT LEAD VERIFICATION',
                                    maxLines: 1,
                                    style: GoogleFonts.gelasio(
                                      color: theme.colorScheme.surface,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 2,
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildInputField(
    String label,
    String hint,
    TextEditingController controller, {
    bool isDropdown = false,
    bool isPhone = false,
    bool isEmail = false,
  }) {
    final foreground = Theme.of(context).colorScheme.onSurface;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            color: foreground.withOpacity(0.72),
            fontSize: 10,
            fontWeight: FontWeight.w600,
            letterSpacing: 1,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          height: 56,
          decoration: BoxDecoration(
            color: foreground.withOpacity(0.05),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: foreground.withOpacity(0.1)),
          ),
          child: Row(
            children: [
              if (isPhone) ...[
                Padding(
                  padding: const EdgeInsets.only(left: 20, right: 10),
                  child: Text(
                    '+91',
                    style: GoogleFonts.inter(
                      color: foreground,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Container(
                  width: 1,
                  height: 20,
                  color: foreground.withOpacity(0.1),
                ),
              ],
              Expanded(
                child: TextField(
                  controller: controller,
                  readOnly: isDropdown,
                  keyboardType: isDropdown
                      ? null
                      : isPhone
                      ? TextInputType.phone
                      : isEmail
                      ? TextInputType.emailAddress
                      : TextInputType.name,
                  inputFormatters: isDropdown || isEmail
                      ? null
                      : isPhone
                      ? Validators.phoneFormatters
                      : Validators.nameFormatters,
                  style: GoogleFonts.inter(
                    color: foreground,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle: GoogleFonts.inter(
                      color: foreground.withOpacity(0.72),
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                    suffixIcon: isDropdown
                        ? Icon(
                            LucideIcons.chevronDown,
                            color: foreground.withOpacity(0.24),
                            size: 16,
                          )
                        : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
