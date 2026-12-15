import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart'
    show apiClientProvider;

/// Web `/investor/referral/closed` parity (web `app/investor/referral/closed/page.tsx`):
/// the "Success Vault" — closed/credited referrals that converted into bookings.
/// Shows referral name, project, converted badge, unit config, date closed and
/// the reward (commission) points earned. Data: `/api/investor/referrals`
/// filtered by status IN [CLOSED, CREDITED, REWARDED, BOOKING_DONE, Booked].
/// Referral points are assigned by the admin only, so a referral stays here
/// as "reward pending" until its status becomes REWARDED (or legacy CREDITED).
class InvestorReferralClosedScreen extends ConsumerStatefulWidget {
  const InvestorReferralClosedScreen({super.key});

  @override
  ConsumerState<InvestorReferralClosedScreen> createState() =>
      _InvestorReferralClosedScreenState();
}

class _InvestorReferralClosedScreenState
    extends ConsumerState<InvestorReferralClosedScreen> {
  static const _gold = Color(0xFFC5A35B);
  static const _emerald = Color(0xFF163A2C);

  // Statuses considered closed/credited (the only ones shown here). REWARDED
  // is the terminal state once the admin assigns points; CREDITED is its
  // legacy name.
  static const _closedStatuses = [
    'CLOSED',
    'CREDITED',
    'REWARDED',
    'BOOKING_DONE',
    'Booked',
  ];

  // Humanised stage labels /api/referrals/history sends that are terminal
  // (no longer in the open pipeline), so they belong in this vault.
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
      // Full referral history (every referral), then keep the terminal ones.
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
        _referrals = list.where(_isClosed).toList();
      } else {
        _error = true;
      }
    } catch (_) {
      if (mounted) _error = true;
    }
    if (mounted) setState(() => _loading = false);
  }

  // ─── Derived data ──────────────────────────────────────────────
  // Raw machine stage (new rows carry `stage`, older rows `status`).
  String _stageOf(dynamic r) =>
      (r is Map ? (r['stage'] ?? r['status']) : null)?.toString() ?? 'CLOSED';
  // Humanised label exactly as /history sends it (may be absent on old rows).
  String _labelOf(dynamic r) => (r is Map ? r['label'] : null)?.toString() ?? '';

  bool _isClosed(dynamic r) {
    final label = _labelOf(r).trim().toLowerCase();
    if (label.isNotEmpty && _closedLabels.contains(label)) return true;
    final stage = _stageOf(r);
    if (_closedStatuses.contains(stage)) return true;
    return _closedLabels.contains(stage.trim().toLowerCase());
  }

  // A declined lead: terminal, but never a conversion — it must not read as a
  // reward-pending booking in the vault.
  bool _isNotTakenUp(dynamic r) {
    final label = _labelOf(r).trim().toLowerCase();
    if (label == 'not taken up') return true;
    final stage = _stageOf(r).trim().toLowerCase();
    return stage == 'not taken up' || stage == 'not_taken_up';
  }

  /// The badge label exactly as the server sends it — e.g. "Not taken up".
  String _displayLabel(dynamic r) {
    final label = _labelOf(r).trim();
    if (label.isNotEmpty) return label;
    if (_isRewarded(r)) return 'Rewarded';
    final stage = _stageOf(r).trim();
    return stage.isEmpty ? 'Closed' : stage;
  }

  // Referral points are assigned by the admin only, so a referral has
  // actually paid out only once it reached REWARDED (or the legacy CREDITED).
  bool _isRewarded(dynamic r) {
    if (_labelOf(r).trim().toLowerCase() == 'rewarded') return true;
    final s = _stageOf(r);
    return s == 'REWARDED' ||
        s == 'CREDITED' ||
        s.trim().toLowerCase() == 'rewarded';
  }

  String _name(dynamic r) =>
      (r is Map ? (r['name'] ?? r['referralName'] ?? r['clientName']) : null)
          ?.toString() ??
      'Referral';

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

  String _unitConfig(dynamic r) {
    final booking = r['bookingId'];
    if (booking is Map) {
      final config = (booking['configuration'] ?? '').toString().trim();
      final unit = (booking['unitNumber'] ?? '').toString().trim();
      if (config.isNotEmpty && unit.isNotEmpty) return '$config - Unit $unit';
      if (config.isNotEmpty) return config;
      if (unit.isNotEmpty) return 'Unit $unit';
    }
    return 'Premium Suite';
  }

  num _points(dynamic r) {
    final p = r['pointsEarned'] ?? r['rewardAmount'] ?? r['points'] ?? 0;
    return p is num ? p : (num.tryParse(p.toString()) ?? 0);
  }

  String _closedDate(dynamic r) {
    final raw =
        r['closedAt'] ??
        r['creditedAt'] ??
        r['updatedAt'] ??
        r['createdAt'] ??
        r['date'];
    if (raw == null) return '';
    final parsed = DateTime.tryParse(raw.toString());
    if (parsed == null) return '';
    final d = parsed.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year}';
  }

  // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? Colors.black : const Color(0xFFD4CFBC);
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
                  ? _buildError(muted)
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
                context.go('/investor/home');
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
                  'SUCCESS VAULT',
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
              const Icon(LucideIcons.trophy, size: 14, color: _gold),
              const SizedBox(width: 8),
              Text(
                '${_referrals.length} CONVERTED',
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
    final unitConfig = _unitConfig(r);
    final points = _points(r);
    final date = _closedDate(r);
    // Points are credited by the admin after closing, so only REWARDED
    // (legacy CREDITED) counts as a verified, paid-out conversion.
    final rewarded = _isRewarded(r);
    // A declined lead is terminal but never a conversion — it gets its own
    // honest badge instead of "reward pending".
    final notTakenUp = _isNotTakenUp(r);
    final label = _displayLabel(r);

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
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            style: GoogleFonts.inter(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: textPrimary,
                            ),
                          ),
                        ),
                        // The verified tick only once the admin has assigned
                        // points — an unrewarded booking is not earned yet.
                        if (rewarded) ...[
                          const SizedBox(width: 6),
                          const Icon(
                            LucideIcons.badgeCheck,
                            size: 16,
                            color: _emerald,
                          ),
                        ],
                      ],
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
                  ],
                ),
              ),
              const SizedBox(width: 12),
              _buildConvertedBadge(rewarded, notTakenUp, label, muted),
            ],
          ),
          const SizedBox(height: 16),
          Divider(height: 1, color: border),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Unit config
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(LucideIcons.hardDrive, size: 11, color: muted),
                        const SizedBox(width: 5),
                        Text(
                          'UNIT CONFIG',
                          style: GoogleFonts.gelasio(
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.5,
                            color: muted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      unitConfig.toUpperCase(),
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              // Reward earned
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'REWARD EARNED',
                    style: GoogleFonts.gelasio(
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.5,
                      color: muted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  // Only rewarded referrals have earned points; a closed but
                  // unrewarded booking shows a muted pending note, and a
                  // declined lead shows nothing earned (never "pending").
                  rewarded
                      ? Text(
                          '+${_formatNumber(points)} PTS',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: _emerald,
                          ),
                        )
                      : Text(
                          notTakenUp ? 'NOT EARNED' : 'REWARD PENDING',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1,
                            color: muted,
                          ),
                        ),
                ],
              ),
            ],
          ),
          if (date.isNotEmpty) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(LucideIcons.calendarCheck, size: 11, color: muted),
                const SizedBox(width: 6),
                Text(
                  'CLOSED $date',
                  style: GoogleFonts.gelasio(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.5,
                    color: muted,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// A referral only converts once the admin assigns points: REWARDED shows
  /// the green "converted" badge, a closed-but-unrewarded referral shows a
  /// muted "reward pending" badge. A declined lead shows its own label exactly
  /// as the server sends it ("Not taken up") so it never reads as a conversion.
  Widget _buildConvertedBadge(
    bool rewarded,
    bool notTakenUp,
    String label,
    Color muted,
  ) {
    final ink = rewarded ? _emerald : muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: ink.withValues(alpha: rewarded ? 0.1 : 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: ink.withValues(alpha: 0.2)),
      ),
      child: Text(
        rewarded
            ? 'CONVERTED'
            : notTakenUp
            ? label
            : 'REWARD PENDING',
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
            LucideIcons.trophy,
            size: 48,
            color: muted.withValues(alpha: 0.4),
          ),
          const SizedBox(height: 20),
          Text(
            'NO CLOSED REFERRALS YET',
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
  Widget _buildError(Color muted) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.alertCircle, size: 44, color: muted),
          const SizedBox(height: 16),
          Text(
            'COULD NOT LOAD SUCCESS VAULT',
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

  // ─── Utilities ─────────────────────────────────────────────────
  String _formatNumber(num value) {
    final s = value.toStringAsFixed(0);
    final buffer = StringBuffer();
    final digits = s.replaceFirst('-', '');
    final neg = s.startsWith('-');
    for (int i = 0; i < digits.length; i++) {
      if (i != 0 && (digits.length - i) % 3 == 0) buffer.write(',');
      buffer.write(digits[i]);
    }
    return neg ? '-${buffer.toString()}' : buffer.toString();
  }
}
