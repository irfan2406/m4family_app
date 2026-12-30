import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart'
    show apiClientProvider;

/// Which referrals [InvestorReferralActiveScreen] lists.
enum InvestorReferralView {
  /// The open pipeline (REFERRALS tile).
  active,

  /// Every referral (TOTAL).
  all,

  /// Booked referrals (BOOKED).
  booked,

  /// Rewarded referrals (REWARDED).
  rewarded,
}

/// Web `/investor/referral/active` parity: active (not yet closed/credited)
/// referrals in the lead pipeline. Shows referral name, project, status and
/// referral code. Mirrors the web "Active Referrals — Lead Matrix" page.
///
/// The TOTAL / BOOKED / REWARDED counts on the Referral & Rewards summary
/// strip open this page in another [view] (routes `/investor/referral/all`,
/// `/booked`, `/rewarded`), listing the referrals behind that count. The
/// customer Referral page opens it too ([customer], `/profile/referral/...`):
/// both portals read the same /api/referrals/history.
class InvestorReferralActiveScreen extends ConsumerStatefulWidget {
  const InvestorReferralActiveScreen({
    super.key,
    this.view = InvestorReferralView.active,
    this.customer = false,
  });

  /// Which referrals the page lists.
  final InvestorReferralView view;

  /// Opened from the customer portal: the customer page background (the
  /// theme's) and customer Home when there is no page to go back to.
  final bool customer;

  @override
  ConsumerState<InvestorReferralActiveScreen> createState() =>
      _InvestorReferralActiveScreenState();
}

class _InvestorReferralActiveScreenState
    extends ConsumerState<InvestorReferralActiveScreen> {
  // Statuses considered closed/credited (excluded from the active list).
  // REWARDED is the terminal state once the admin assigns points; CREDITED
  // is its legacy name.
  static const _closedStatuses = [
    'CLOSED',
    'CREDITED',
    'REWARDED',
    'BOOKING_DONE',
    'Booked',
  ];

  // Humanised stage labels /api/referrals/history sends that mean the referral
  // is no longer in the open pipeline.
  static const _closedLabels = [
    'booked',
    'customer account made',
    'rewarded',
    'not taken up',
  ];

  List<dynamic> _referrals = [];
  bool _loading = true;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = false;
    });
    try {
      final api = ref.read(apiClientProvider);
      // Full referral history (every referral), then keep the open pipeline.
      final res = await api.getReferralHistory();
      if (!mounted) return;
      if (res.statusCode == 200 && res.data['status'] == true) {
        final hd = res.data['data'];
        final rows = hd is List
            ? hd
            : (hd is Map
                  ? (hd['referrals'] ?? hd['history'] ?? hd['items'])
                  : null);
        final list = rows is List ? List<dynamic>.from(rows) : <dynamic>[];
        _referrals = switch (widget.view) {
          InvestorReferralView.active =>
            list.where((r) => !_isClosed(r)).toList(),
          InvestorReferralView.all => list,
          InvestorReferralView.booked => list.where(_isBooked).toList(),
          InvestorReferralView.rewarded => list.where(_isRewarded).toList(),
        };
      } else {
        _error = true;
      }
    } catch (_) {
      if (mounted) _error = true;
    }
    if (mounted) setState(() => _loading = false);
  }

  String _name(dynamic r) =>
      (r is Map ? (r['name'] ?? r['referralName'] ?? r['clientName']) : null)
          ?.toString() ??
      'Referral';

  // Raw machine stage (new rows carry `stage`, older rows `status`).
  String _stageOf(dynamic r) =>
      (r is Map ? (r['stage'] ?? r['status']) : null)?.toString() ?? 'NEW';
  // Humanised label exactly as /history sends it (may be absent on old rows).
  String _labelOf(dynamic r) => (r is Map ? r['label'] : null)?.toString() ?? '';

  bool _isClosed(dynamic r) {
    final label = _labelOf(r).trim().toLowerCase();
    if (label.isNotEmpty && _closedLabels.contains(label)) return true;
    final stage = _stageOf(r);
    if (_closedStatuses.contains(stage)) return true;
    return _closedLabels.contains(stage.trim().toLowerCase());
  }

  // Booked — the same test the summary strip's BOOKED count falls back to.
  bool _isBooked(dynamic r) =>
      _labelOf(r).trim().toLowerCase() == 'booked' ||
      _stageOf(r) == 'Booked' ||
      _stageOf(r) == 'BOOKING_DONE';

  // Referral points are assigned by the admin only, so a referral has
  // actually paid out only once it reached REWARDED (or the legacy CREDITED).
  bool _isRewarded(dynamic r) {
    if (_labelOf(r).trim().toLowerCase() == 'rewarded') return true;
    final s = _stageOf(r);
    return s == 'REWARDED' ||
        s == 'CREDITED' ||
        s.trim().toLowerCase() == 'rewarded';
  }

  /// The badge label exactly as the server sends it — e.g. "In discussion".
  /// Falls back to a computed label only when the row carries no `label`.
  String _displayLabel(dynamic r) {
    final label = _labelOf(r).trim();
    if (label.isNotEmpty) return label;
    if (_isRewarded(r)) return 'Rewarded';
    final stage = _stageOf(r).trim();
    return stage.isEmpty ? 'New' : stage;
  }

  String _project(dynamic r) {
    if (r is! Map) return 'M4 Property';
    final pid = r['projectId'];
    final proj =
        r['project'] ??
        r['projectName'] ??
        (pid is Map ? (pid['title'] ?? pid['name']) : null);
    final s = proj?.toString();
    return (s == null || s.isEmpty) ? 'M4 Property' : s;
  }

  String _code(dynamic r) =>
      (r is Map ? (r['referralCode'] ?? '') : '').toString();

  String _phone(dynamic r) =>
      (r is Map ? (r['phone'] ?? r['referralPhone'] ?? r['mobile'] ?? '') : '')
          .toString();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = widget.customer
        ? Theme.of(context).scaffoldBackgroundColor
        : isDark
        ? Colors.black
        : const Color(0xFFD4CFBC);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0C312B);
    final muted = (isDark ? Colors.white : const Color(0xFF0C312B)).withValues(
      alpha: 0.5,
    );
    final border = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        // Edge-to-edge: content runs under the gesture bar so scrolling fills
        // the screen. Trailing padding keeps the last item reachable.
        bottom: false,
        child: Column(
          children: [
            _buildHeader(textPrimary, muted, border),
            Expanded(
              child: _loading
                  ? Center(
                      child: CircularProgressIndicator.adaptive(
                        valueColor: AlwaysStoppedAnimation<Color>(
                          M4Theme.loaderGreen(context),
                        ),
                        strokeWidth: 2,
                      ),
                    )
                  : _error
                  ? _buildError(textPrimary, muted)
                  : _referrals.isEmpty
                  ? _buildEmpty(muted)
                  : _buildList(isDark, textPrimary, muted, border),
            ),
          ],
        ),
      ),
    );
  }

  // ─── Header ──────────────────────────────────────────────────────────────
  Widget _buildHeader(Color textPrimary, Color muted, Color border) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
      child: Row(
        children: [
          GestureDetector(
            onTap: () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go(widget.customer ? '/home' : '/investor/home');
              }
            },
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: border),
              ),
              child: Icon(LucideIcons.arrowLeft, size: 16, color: textPrimary),
            ),
          ),
          Expanded(
            child: Column(
              children: [
                Text(
                  switch (widget.view) {
                    InvestorReferralView.active => 'ACTIVE REFERRALS',
                    InvestorReferralView.all => 'ALL REFERRALS',
                    InvestorReferralView.booked => 'BOOKED REFERRALS',
                    InvestorReferralView.rewarded => 'REWARDED REFERRALS',
                  },
                  textAlign: TextAlign.center,
                  style: GoogleFonts.gelasio(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2,
                    color: textPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 36),
        ],
      ),
    );
  }

  // ─── List ────────────────────────────────────────────────────────────────
  Widget _buildList(bool isDark, Color textPrimary, Color muted, Color border) {
    final card = isDark
        ? Colors.white.withValues(alpha: 0.03)
        : const Color(0xFFF4EFE3);

    return RefreshIndicator.adaptive(
      onRefresh: _load,
      color: M4Theme.loaderGreen(context),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 100),
        children: [
          // Count summary chip
          Row(
            children: [
              Icon(LucideIcons.users, size: 14, color: muted),
              const SizedBox(width: 8),
              Text(
                widget.view == InvestorReferralView.active
                    ? '${_referrals.length} IN PIPELINE'
                    : '${_referrals.length} '
                          '${_referrals.length == 1 ? 'REFERRAL' : 'REFERRALS'}',
                style: GoogleFonts.gelasio(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2,
                  color: muted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ..._referrals.map(
            (r) => _buildCard(r, card, textPrimary, muted, border),
          ),
        ],
      ),
    );
  }

  Widget _buildCard(
    dynamic r,
    Color card,
    Color textPrimary,
    Color muted,
    Color border,
  ) {
    final name = _name(r);
    final project = _project(r);
    // The label exactly as the server sends it (e.g. "In discussion"). Never
    // upper-cased — the spec requires it verbatim, identical across portals.
    final label = _displayLabel(r);
    final code = _code(r);
    final phone = _phone(r);
    // Points land only after the admin credits them: REWARDED/CREDITED paid
    // out, any other closed status is still waiting on the admin.
    final rewarded = _isRewarded(r);
    final rewardPending = !rewarded && _isClosed(r);

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      project.toUpperCase(),
                      style: GoogleFonts.gelasio(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.5,
                        color: muted,
                      ),
                    ),
                    if (code.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        code,
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1,
                          color: M4Theme.premiumBlue,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              _buildStatusBadge(label, rewarded, rewardPending, border, muted),
            ],
          ),
          // The phone number under a thin line. (The "PIPELINE STATUS" label
          // that sat beside it was removed: it told the user nothing — the
          // status is the badge above.)
          if (phone.isNotEmpty) ...[
            const SizedBox(height: 16),
            Divider(height: 1, color: border),
            const SizedBox(height: 12),
            Text(
              phone,
              style: GoogleFonts.inter(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: textPrimary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatusBadge(
    String label,
    bool rewarded,
    bool rewardPending,
    Color border,
    Color muted,
  ) {
    // Green once the admin has rewarded the referral, muted while a closed
    // referral still awaits points, blue for open pipeline statuses.
    final ink = rewarded
        ? const Color(0xFF163A2C)
        : rewardPending
        ? muted
        : M4Theme.premiumBlue;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: rewarded
            ? const Color(0xFF163A2C).withValues(alpha: 0.06)
            : M4Theme.premiumBlue.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: rewarded
              ? const Color(0xFF163A2C).withValues(alpha: 0.2)
              : border,
        ),
      ),
      child: Text(
        rewardPending ? 'REWARD PENDING' : label,
        style: GoogleFonts.inter(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          letterSpacing: 1,
          color: ink,
        ),
      ),
    );
  }

  // ─── Empty ───────────────────────────────────────────────────────────────
  Widget _buildEmpty(Color muted) {
    return RefreshIndicator.adaptive(
      onRefresh: _load,
      color: M4Theme.loaderGreen(context),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(height: MediaQuery.of(context).size.height * 0.28),
          Icon(
            LucideIcons.users,
            size: 48,
            color: muted.withValues(alpha: 0.4),
          ),
          const SizedBox(height: 20),
          Text(
            switch (widget.view) {
              InvestorReferralView.active => 'NO ACTIVE REFERRALS IN PIPELINE',
              InvestorReferralView.all => 'NO REFERRALS YET',
              InvestorReferralView.booked => 'NO BOOKED REFERRALS',
              InvestorReferralView.rewarded => 'NO REWARDED REFERRALS',
            },
            textAlign: TextAlign.center,
            style: GoogleFonts.gelasio(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 2,
              color: muted,
            ),
          ),
        ],
      ),
    );
  }

  // ─── Error ───────────────────────────────────────────────────────────────
  Widget _buildError(Color textPrimary, Color muted) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.alertCircle, size: 44, color: muted),
          const SizedBox(height: 16),
          Text(
            'COULD NOT LOAD REFERRALS',
            style: GoogleFonts.gelasio(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 2,
              color: muted,
            ),
          ),
          const SizedBox(height: 20),
          GestureDetector(
            onTap: _load,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              decoration: BoxDecoration(
                color: M4Theme.premiumBlue,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'RETRY',
                style: GoogleFonts.gelasio(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2,
                  color: const Color(0xFFF4EFE3),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
