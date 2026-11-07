import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/utils/api_error.dart';
import 'package:m4_mobile/core/utils/validators.dart';
import 'package:m4_mobile/presentation/widgets/top_toast.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';
import 'package:m4_mobile/presentation/widgets/ios/ios_sheets.dart';

/// Investor `/investor/referral` parity (web `app/investor/referral/page.tsx`):
/// referral code card, stats (points / active / closed), quick redeem, refer &
/// share actions, active referrals list and point history.
/// Data: `/api/investor/wallet`, `/api/investor/referrals`, `/api/rewards/transactions`.
class InvestorReferralScreen extends ConsumerStatefulWidget {
  const InvestorReferralScreen({super.key});

  @override
  ConsumerState<InvestorReferralScreen> createState() =>
      _InvestorReferralScreenState();
}

class _InvestorReferralScreenState
    extends ConsumerState<InvestorReferralScreen> {
  // REWARDED is the terminal state once the admin assigns points; CREDITED
  // is its legacy name. Both stay in the closed set so rewarded referrals
  // keep listing as closed.
  static const _closedStatuses = {
    'CLOSED',
    'CREDITED',
    'REWARDED',
    'BOOKING_DONE',
    'Booked',
  };

  Map<String, dynamic>? _wallet;
  List<dynamic> _referrals = [];
  List<dynamic> _transactions = [];
  bool _loading = true;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    final api = ref.read(apiClientProvider);
    try {
      final results = await Future.wait([
        api.getInvestorWallet(),
        api.get('/api/investor/referrals'),
        api.get('/api/rewards/transactions'),
      ]);
      if (!mounted) return;
      final w = results[0];
      final r = results[1];
      final t = results[2];

      if (w.data is Map && w.data['status'] == true && w.data['data'] is Map) {
        _wallet = Map<String, dynamic>.from(w.data['data'] as Map);
      }
      if (r.data is Map && r.data['status'] == true && r.data['data'] is List) {
        _referrals = List<dynamic>.from(r.data['data'] as List);
      }
      if (t.data is Map && t.data['status'] == true && t.data['data'] is List) {
        _transactions = List<dynamic>.from(t.data['data'] as List);
      }
      _error = false;
    } catch (_) {
      if (mounted) _error = true;
    }
    if (mounted) setState(() => _loading = false);
  }

  // ─── Derived data ──────────────────────────────────────────────
  num _points() {
    final w = _wallet;
    if (w == null) return 0;
    return (w['balance'] ?? w['availableBalance'] ?? 0) as num? ?? 0;
  }

  bool _isClosed(dynamic r) =>
      _closedStatuses.contains((r is Map ? r['status'] : null)?.toString());

  // Referral points are assigned by the admin only, so a referral has
  // actually paid out only once it reached REWARDED (or the legacy CREDITED).
  bool _isRewarded(dynamic r) {
    final s = (r is Map ? r['status'] : null)?.toString();
    return s == 'REWARDED' || s == 'CREDITED';
  }

  List<dynamic> get _activeReferrals =>
      _referrals.where((r) => !_isClosed(r)).toList();
  int get _closedCount => _referrals.where(_isClosed).length;

  String _referralCode() {
    final user = ref.read(authProvider).user;
    final code = user?['referralCode']?.toString();
    if (code == null || code.isEmpty) return 'N/A';
    return code;
  }

  String _refName(dynamic r) =>
      (r['referralName'] ?? r['clientName'] ?? 'REFERRAL').toString();
  String _refStatus(dynamic r) => (r['status'] ?? 'NEW').toString();
  String _refProject(dynamic r) {
    final pid = r['projectId'];
    if (pid is Map) return (pid['title'] ?? 'M4 PROJECT').toString();
    return (r['projectName'] ?? 'M4 PROJECT').toString();
  }

  // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? Colors.black : const Color(0xFFD4CFBC);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0C312B);

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        // Edge-to-edge: content runs under the gesture bar so scrolling fills
        // the screen. Trailing padding keeps the last item reachable.
        bottom: false,
        child: Column(
          children: [
            _buildHeader(isDark, textPrimary),
            Expanded(
              child: _loading
                  ? Center(
                      child: CircularProgressIndicator.adaptive(
                        valueColor: AlwaysStoppedAnimation<Color>(
                          isDark ? Colors.white : const Color(0xFF0C312B),
                        ),
                      ),
                    )
                  : _error && _wallet == null && _referrals.isEmpty
                  ? _buildErrorState(isDark, textPrimary)
                  : RefreshIndicator.adaptive(
                      onRefresh: _load,
                      color: isDark ? Colors.white : const Color(0xFF0C312B),
                      backgroundColor: isDark
                          ? const Color(0xFF141B3A)
                          : const Color(0xFFF4EFE3),
                      child: SingleChildScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 12),
                            _buildCodeCard(isDark, textPrimary),
                            const SizedBox(height: 20),
                            _buildStatsRow(isDark, textPrimary),
                            const SizedBox(height: 20),
                            _buildRedeemButton(isDark, textPrimary),
                            const SizedBox(height: 20),
                            _buildActionGrid(isDark, textPrimary),
                            const SizedBox(height: 32),
                            _buildSectionHeader(
                              'ACTIVE REFERRALS',
                              LucideIcons.users,
                              isDark,
                              textPrimary,
                            ),
                            const SizedBox(height: 16),
                            _buildReferralsList(isDark, textPrimary),
                            const SizedBox(height: 32),
                            _buildSectionHeader(
                              'POINT HISTORY',
                              LucideIcons.history,
                              isDark,
                              textPrimary,
                            ),
                            const SizedBox(height: 16),
                            _buildHistoryList(isDark, textPrimary),
                            const SizedBox(height: 100),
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

  // ─── Header ────────────────────────────────────────────────────
  Widget _buildHeader(bool isDark, Color textPrimary) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
      child: Row(
        children: [
          GestureDetector(
            onTap: () =>
                context.canPop() ? context.pop() : context.go('/investor/home'),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: textPrimary.withValues(alpha: 0.05),
                shape: BoxShape.circle,
                border: Border.all(color: textPrimary.withValues(alpha: 0.1)),
              ),
              child: Icon(LucideIcons.arrowLeft, size: 16, color: textPrimary),
            ),
          ),
          Expanded(
            child: Text(
              'REFERRAL & REWARDS',
              textAlign: TextAlign.center,
              style: GoogleFonts.gelasio(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: textPrimary,
                letterSpacing: 1.5,
              ),
            ),
          ),
          const SizedBox(width: 36),
        ],
      ),
    );
  }

  // ─── Referral Code Card ────────────────────────────────────────
  Widget _buildCodeCard(bool isDark, Color textPrimary) {
    final code = _referralCode();
    final card = isDark
        ? Colors.white.withValues(alpha: 0.03)
        : const Color(0xFFF4EFE3);
    final border = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 24),
      decoration: BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.05),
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
              color: textPrimary.withValues(alpha: 0.75),
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              color: textPrimary.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  code,
                  style: GoogleFonts.gelasio(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 3,
                    // Was the gold accent — plain ink now (white on dark, since
                    // black there would be unreadable).
                    color: isDark ? Colors.white : const Color(0xFF0C312B),
                  ),
                ),
                const SizedBox(width: 12),
                GestureDetector(
                  onTap: () {
                    if (code == 'N/A') return;
                    Clipboard.setData(ClipboardData(text: code));
                    _toast('Referral code copied to clipboard!', success: true);
                  },
                  child: Icon(
                    LucideIcons.copy,
                    size: 16,
                    color: textPrimary.withValues(alpha: 0.75),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ─── Stats Row ─────────────────────────────────────────────────
  Widget _buildStatsRow(bool isDark, Color textPrimary) {
    return Row(
      children: [
        Expanded(
          child: _statCard('POINTS', _points().toString(), isDark, textPrimary),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _statCard(
            'REFERRALS',
            _activeReferrals.length.toString(),
            isDark,
            textPrimary,
            // Opens the Active Referrals list. The screen and its route were
            // already there; nothing had ever linked to them, so the count
            // just sat inert.
            onTap: () => context.push('/investor/referral/active'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _statCard(
            'CLOSED',
            _closedCount.toString(),
            isDark,
            textPrimary,
            // Opens the Closed Referrals list — the same situation REFERRALS
            // was in: screen and route already built, nothing linking to them.
            onTap: () => context.push('/investor/referral/closed'),
          ),
        ),
      ],
    );
  }

  /// One stat tile. [onTap] is optional — a card without one is drawn
  /// exactly as before, with no gesture attached to it at all.
  Widget _statCard(
    String label,
    String value,
    bool isDark,
    Color textPrimary, {
    VoidCallback? onTap,
  }) {
    final card = isDark
        ? Colors.white.withValues(alpha: 0.03)
        : const Color(0xFFF4EFE3);
    final border = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);
    final tile = Container(
      padding: const EdgeInsets.symmetric(vertical: 22),
      decoration: BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: border),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: GoogleFonts.gelasio(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
              color: textPrimary.withValues(alpha: 0.75),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: GoogleFonts.gelasio(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: textPrimary,
              height: 1,
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return tile;
    return GestureDetector(
      // The whole tile, padding included — not just the two text runs.
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: tile,
    );
  }

  // ─── Quick Redeem ──────────────────────────────────────────────
  Widget _buildRedeemButton(bool isDark, Color textPrimary) {
    return GestureDetector(
      onTap: () async {
        await context.push('/investor/referral/redeem', extra: _points());
        if (mounted) _load();
      },
      child: Container(
        width: double.infinity,
        height: 56,
        decoration: BoxDecoration(
          color: textPrimary,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: textPrimary.withValues(alpha: 0.5),
              blurRadius: 15,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              'REDEEM REWARDS',
              style: GoogleFonts.gelasio(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 2,
                color: isDark
                    ? const Color(0xFF0C312B)
                    : const Color(0xFFF4EFE3),
              ),
            ),
            const SizedBox(width: 12),
            Icon(
              LucideIcons.gift,
              size: 18,
              color: isDark ? const Color(0xFF0C312B) : const Color(0xFFF4EFE3),
            ),
          ],
        ),
      ),
    );
  }

  // ─── Action Grid (Refer / Share) ───────────────────────────────
  Widget _buildActionGrid(bool isDark, Color textPrimary) {
    return Row(
      children: [
        Expanded(
          child: _actionCard(
            LucideIcons.users,
            'REFER FRIEND',
            isDark,
            textPrimary,
            () => _showReferralForm(isDark, textPrimary),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: _actionCard(
            LucideIcons.share2,
            'SHARE CODE',
            isDark,
            textPrimary,
            () {
              final code = _referralCode();
              final text = 'Join M4 Family using my referral code: $code';
              Clipboard.setData(ClipboardData(text: text));
              _toast('Referral link copied to clipboard!', success: true);
            },
          ),
        ),
      ],
    );
  }

  Widget _actionCard(
    IconData icon,
    String label,
    bool isDark,
    Color textPrimary,
    VoidCallback onTap,
  ) {
    final card = isDark
        ? Colors.white.withValues(alpha: 0.03)
        : const Color(0xFFF4EFE3);
    final border = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 130,
        decoration: BoxDecoration(
          color: card,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: border),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: textPrimary.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: border),
              ),
              child: Icon(icon, size: 22, color: textPrimary),
            ),
            const SizedBox(height: 14),
            Text(
              label,
              style: GoogleFonts.gelasio(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.5,
                color: textPrimary.withValues(alpha: 0.75),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── Section Header ────────────────────────────────────────────
  Widget _buildSectionHeader(
    String title,
    IconData icon,
    bool isDark,
    Color textPrimary,
  ) {
    return Row(
      children: [
        Text(
          title,
          style: GoogleFonts.gelasio(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 2,
            color: textPrimary.withValues(alpha: 0.72),
          ),
        ),
        const Spacer(),
        Icon(icon, size: 14, color: textPrimary.withValues(alpha: 0.15)),
      ],
    );
  }

  // ─── Active Referrals List ─────────────────────────────────────
  Widget _buildReferralsList(bool isDark, Color textPrimary) {
    final active = _activeReferrals;
    if (active.isEmpty) {
      return _emptyBox('NO ACTIVE REFERRALS YET', isDark, textPrimary);
    }
    return Column(
      children: active
          .map((r) => _referralCard(r, isDark, textPrimary))
          .toList(),
    );
  }

  Widget _referralCard(dynamic r, bool isDark, Color textPrimary) {
    final card = isDark
        ? Colors.white.withValues(alpha: 0.03)
        : const Color(0xFFF4EFE3);
    final border = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);
    final name = _refName(r);
    final project = _refProject(r);
    final status = _refStatus(r);
    final code = (r is Map ? r['referralCode'] : null)?.toString();
    // Points land only after the admin credits them: REWARDED/CREDITED paid
    // out, any other closed status is still waiting on the admin. The list
    // renders active referrals only, but keep the chip truthful regardless.
    final rewarded = _isRewarded(r);
    final rewardPending = !rewarded && _isClosed(r);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: textPrimary.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: border),
            ),
            child: Icon(LucideIcons.users, size: 20, color: textPrimary),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.toUpperCase(),
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  project.toUpperCase(),
                  style: GoogleFonts.gelasio(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.5,
                    // Was the gold accent — plain ink now.
                    color: isDark ? Colors.white : const Color(0xFF0C312B),
                  ),
                ),
                if (code != null && code.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    code,
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                      // Was _gold — slightly muted ink so it still reads as
                      // secondary next to the name above it.
                      color: (isDark ? Colors.white : const Color(0xFF0C312B))
                          .withValues(alpha: 0.65),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: rewarded
                  ? const Color(0xFF163A2C).withValues(alpha: 0.08)
                  : textPrimary.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: rewarded
                    ? const Color(0xFF163A2C).withValues(alpha: 0.2)
                    : border,
              ),
            ),
            child: Text(
              rewarded
                  ? 'REWARDED'
                  : rewardPending
                  ? 'REWARD PENDING'
                  : status.toUpperCase(),
              style: GoogleFonts.inter(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                letterSpacing: 1,
                color: rewarded
                    ? const Color(0xFF163A2C)
                    : rewardPending
                    ? textPrimary.withValues(alpha: 0.45)
                    : textPrimary.withValues(alpha: 0.75),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Point History List ────────────────────────────────────────
  Widget _buildHistoryList(bool isDark, Color textPrimary) {
    if (_transactions.isEmpty) {
      return _emptyBox('NO RECENT HISTORY', isDark, textPrimary);
    }
    return Column(
      children: _transactions
          .map((t) => _historyItem(t, isDark, textPrimary))
          .toList(),
    );
  }

  Widget _historyItem(dynamic txn, bool isDark, Color textPrimary) {
    final border = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);
    final type = (txn['type'] ?? 'CREDIT').toString();
    final reference = (txn['reference'] ?? '').toString();
    final status = (txn['status'] ?? '').toString();
    final amount = txn['amount'] ?? txn['points'] ?? 0;
    final isDebit = type.toUpperCase() == 'DEBIT';
    final date = _formatDate(txn['createdAt']);

    final title = reference.isNotEmpty
        ? '${type.toUpperCase()} - $reference'
        : type.toUpperCase();

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.03)
            : const Color(0xFFF4EFE3),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.inter(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  date,
                  style: GoogleFonts.inter(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: textPrimary.withValues(alpha: 0.72),
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${isDebit ? '-' : '+'}$amount',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isDebit ? Colors.redAccent : const Color(0xFF163A2C),
                ),
              ),
              if (status.isNotEmpty)
                Text(
                  'STATUS: ${status.toUpperCase()}',
                  style: GoogleFonts.inter(
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                    color: textPrimary.withValues(alpha: 0.72),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ─── Shared widgets ────────────────────────────────────────────
  Widget _emptyBox(String label, bool isDark, Color textPrimary) {
    final border = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 40),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.03)
            : const Color(0xFFF4EFE3),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
      ),
      child: Center(
        child: Text(
          label,
          style: GoogleFonts.gelasio(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 2,
            color: textPrimary.withValues(alpha: 0.72),
          ),
        ),
      ),
    );
  }

  Widget _buildErrorState(bool isDark, Color textPrimary) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              LucideIcons.alertCircle,
              size: 40,
              color: textPrimary.withValues(alpha: 0.3),
            ),
            const SizedBox(height: 16),
            Text(
              'FAILED TO LOAD REWARD HUB',
              textAlign: TextAlign.center,
              style: GoogleFonts.gelasio(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.5,
                color: textPrimary.withValues(alpha: 0.75),
              ),
            ),
            const SizedBox(height: 20),
            GestureDetector(
              onTap: _load,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  // Was the gold accent — matches the app's black CTA style.
                  color: isDark ? Colors.white : const Color(0xFF0C312B),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  'RETRY',
                  style: GoogleFonts.gelasio(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2,
                    color: isDark
                        ? const Color(0xFF0C312B)
                        : const Color(0xFFF4EFE3),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  // REFERRAL FORM — Modal bottom sheet (web "form" step)
  // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  void _showReferralForm(bool isDark, Color textPrimary) {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    String? selectedProjectId;
    bool submitting = false;

    final border = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);

    showM4Sheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Container(
              padding: EdgeInsets.only(
                left: 28,
                right: 28,
                top: 32,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 32,
              ),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF141B3A)
                    : const Color(0xFFF4EFE3),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(40),
                ),
                border: Border.all(color: border),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: textPrimary.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 28),
                    Text(
                      'NEW\nREFERRAL',
                      style: GoogleFonts.gelasio(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                        height: 1.1,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'REFER & EARN REWARDS',
                      style: GoogleFonts.gelasio(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 2,
                        color: textPrimary.withValues(alpha: 0.72),
                      ),
                    ),
                    const SizedBox(height: 32),

                    // Project selector
                    _formLabel('SELECT PROJECT', textPrimary),
                    const SizedBox(height: 10),
                    Consumer(
                      builder: (ctx, ref, _) {
                        final projectsAsync = ref.watch(projectsProvider);
                        return projectsAsync.when(
                          loading: () => Container(
                            height: 56,
                            decoration: _inputBox(isDark, textPrimary),
                            child: Center(
                              child: SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator.adaptive(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    isDark
                                        ? Colors.white
                                        : const Color(0xFF0C312B),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          error: (_, __) => Container(
                            height: 56,
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            decoration: _inputBox(isDark, textPrimary),
                            child: Text(
                              'COULD NOT LOAD PROJECTS',
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                fontWeight: FontWeight.w500,
                                color: textPrimary.withValues(alpha: 0.72),
                              ),
                            ),
                          ),
                          // Opens just below the field (the stock dropdown
                          // opened on top of it, hiding the label and field).
                          data: (projects) {
                            final options = [
                              for (final p in projects)
                                if ((p['_id']?.toString() ?? '').isNotEmpty)
                                  MapEntry(
                                    p['_id'].toString(),
                                    (p['title'] ?? p['name'] ?? 'PROJECT')
                                        .toString()
                                        .toUpperCase(),
                                  ),
                            ];
                            String? selectedTitle;
                            for (final o in options) {
                              if (o.key == selectedProjectId) {
                                selectedTitle = o.value;
                              }
                            }
                            return Builder(
                              builder: (fieldContext) => GestureDetector(
                                onTap: () async {
                                  final picked = await _openProjectMenu(
                                    fieldContext,
                                    options,
                                    selectedProjectId,
                                    isDark,
                                    textPrimary,
                                  );
                                  if (picked != null && ctx.mounted) {
                                    setModalState(
                                      () => selectedProjectId = picked,
                                    );
                                  }
                                },
                                child: Container(
                                  height: 56,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                  ),
                                  decoration: _inputBox(isDark, textPrimary),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          selectedTitle ?? 'SELECT PROJECT',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.inter(
                                            fontSize: 11,
                                            fontWeight: selectedTitle == null
                                                ? FontWeight.w500
                                                : FontWeight.w600,
                                            letterSpacing: 0.6,
                                            color: selectedTitle == null
                                                ? textPrimary.withValues(
                                                    alpha: 0.72,
                                                  )
                                                : textPrimary,
                                          ),
                                        ),
                                      ),
                                      Icon(
                                        LucideIcons.chevronDown,
                                        size: 16,
                                        color: textPrimary.withValues(
                                          alpha: 0.3,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                    const SizedBox(height: 20),

                    _formLabel("FRIEND'S NAME", textPrimary),
                    const SizedBox(height: 10),
                    _formField(
                      nameCtrl,
                      'Enter Full Name',
                      isDark,
                      textPrimary,
                      type: TextInputType.name,
                      inputFormatters: Validators.nameFormatters,
                    ),
                    const SizedBox(height: 20),

                    _formLabel('MOBILE NUMBER', textPrimary),
                    const SizedBox(height: 10),
                    _formField(
                      phoneCtrl,
                      'Enter Mobile Number',
                      isDark,
                      textPrimary,
                      type: TextInputType.phone,
                      inputFormatters: Validators.phoneFormatters,
                    ),
                    const SizedBox(height: 20),

                    _formLabel("FRIEND'S EMAIL", textPrimary),
                    const SizedBox(height: 10),
                    _formField(
                      emailCtrl,
                      'Enter Email Address',
                      isDark,
                      textPrimary,
                      type: TextInputType.emailAddress,
                      inputFormatters: Validators.emailFormatters,
                    ),
                    const SizedBox(height: 32),

                    GestureDetector(
                      onTap: submitting
                          ? null
                          : () async {
                              final vErr =
                                  Validators.nameError(
                                    nameCtrl.text,
                                    field: "friend's name",
                                  ) ??
                                  Validators.phoneError(phoneCtrl.text) ??
                                  Validators.emailError(emailCtrl.text);
                              // Above the sheet — a SnackBar here was drawn
                              // behind it, so the user saw nothing.
                              if (selectedProjectId == null) {
                                showTopToast(
                                  ctx,
                                  'Please select a project to proceed',
                                );
                                return;
                              }
                              if (vErr != null) {
                                showTopToast(ctx, vErr);
                                return;
                              }
                              setModalState(() => submitting = true);
                              final navigator = Navigator.of(ctx);
                              try {
                                final api = ref.read(apiClientProvider);
                                final res = await api
                                    .post('/api/investor/referrals', {
                                      'projectId': selectedProjectId,
                                      'referralName': nameCtrl.text.trim(),
                                      'referralPhone': phoneCtrl.text.trim(),
                                      'referralEmail': emailCtrl.text.trim(),
                                    });
                                if (!mounted) return;
                                // Only the server's own confirmation counts:
                                // a 200 that says status:false is a refusal.
                                final ok =
                                    res.data is Map &&
                                    res.data['status'] == true;
                                if (ok) {
                                  navigator.pop();
                                  _toast('Referral registered!', success: true);
                                  _load();
                                } else {
                                  final msg = res.data is Map
                                      ? res.data['message']?.toString()
                                      : null;
                                  if (ctx.mounted) {
                                    showTopToast(
                                      ctx,
                                      msg ?? 'Failed to register referral',
                                    );
                                  }
                                  setModalState(() => submitting = false);
                                }
                              } catch (e) {
                                if (mounted) {
                                  if (ctx.mounted) {
                                    showTopToast(
                                      ctx,
                                      friendlyApiError(
                                        e,
                                        fallback:
                                            'Network error — referral not saved.',
                                      ),
                                    );
                                  }
                                  setModalState(() => submitting = false);
                                }
                              }
                            },
                      child: Container(
                        width: double.infinity,
                        height: 56,
                        decoration: BoxDecoration(
                          color: textPrimary,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        alignment: Alignment.center,
                        child: submitting
                            ? SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator.adaptive(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    isDark
                                        ? Colors.black
                                        : const Color(0xFFF4EFE3),
                                  ),
                                ),
                              )
                            : Text(
                                'SUBMIT REFERRAL',
                                style: GoogleFonts.gelasio(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 2,
                                  color: isDark
                                      ? const Color(0xFF0C312B)
                                      : const Color(0xFFF4EFE3),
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

  // ─── Form helpers ──────────────────────────────────────────────
  Widget _formLabel(String text, Color textPrimary) {
    return Text(
      text,
      style: GoogleFonts.gelasio(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.5,
        color: textPrimary.withValues(alpha: 0.72),
      ),
    );
  }

  /// The New Referral project menu: opens just below the field, exactly as
  /// wide as it, with the chosen project ticked — same style as the
  /// configuration menu on the project pages.
  Future<String?> _openProjectMenu(
    BuildContext fieldContext,
    List<MapEntry<String, String>> options,
    String? selectedId,
    bool isDark,
    Color textPrimary,
  ) {
    final box = fieldContext.findRenderObject() as RenderBox?;
    final overlay =
        Navigator.of(fieldContext).overlay?.context.findRenderObject()
            as RenderBox?;
    if (box == null || overlay == null) return Future.value();
    final topLeft = box.localToGlobal(
      Offset(0, box.size.height + 6),
      ancestor: overlay,
    );
    final position = RelativeRect.fromRect(
      Rect.fromLTWH(topLeft.dx, topLeft.dy, box.size.width, 0),
      Offset.zero & overlay.size,
    );
    return showMenu<String>(
      context: fieldContext,
      position: position,
      color: isDark ? const Color(0xFF141B3A) : const Color(0xFFF4EFE3),
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shadowColor: Colors.black.withValues(alpha: 0.25),
      // A long project list scrolls instead of covering the whole sheet.
      constraints: BoxConstraints(
        minWidth: box.size.width,
        maxWidth: box.size.width,
        maxHeight: 280,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: textPrimary.withValues(alpha: 0.12)),
      ),
      menuPadding: const EdgeInsets.symmetric(vertical: 6),
      items: [
        for (final o in options)
          PopupMenuItem<String>(
            value: o.key,
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Container(
              height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: o.key == selectedId
                    ? textPrimary.withValues(alpha: 0.08)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      o.value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: o.key == selectedId
                            ? FontWeight.w700
                            : FontWeight.w500,
                        letterSpacing: 0.6,
                        color: textPrimary.withValues(
                          alpha: o.key == selectedId ? 1 : 0.8,
                        ),
                      ),
                    ),
                  ),
                  if (o.key == selectedId)
                    Icon(LucideIcons.check, size: 16, color: textPrimary),
                ],
              ),
            ),
          ),
      ],
    );
  }

  BoxDecoration _inputBox(bool isDark, Color textPrimary) {
    return BoxDecoration(
      color: textPrimary.withValues(alpha: isDark ? 0.05 : 0.03),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: textPrimary.withValues(alpha: 0.08)),
    );
  }

  Widget _formField(
    TextEditingController controller,
    String hint,
    bool isDark,
    Color textPrimary, {
    TextInputType type = TextInputType.text,
    List<TextInputFormatter>? inputFormatters,
  }) {
    return Container(
      height: 56,
      decoration: _inputBox(isDark, textPrimary),
      child: TextField(
        controller: controller,
        keyboardType: type,
        inputFormatters: inputFormatters,
        style: GoogleFonts.inter(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: textPrimary,
        ),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: GoogleFonts.inter(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: textPrimary.withValues(alpha: 0.72),
          ),
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
        ),
      ),
    );
  }

  // ─── Utilities ─────────────────────────────────────────────────
  String _formatDate(dynamic raw) {
    if (raw == null) return '';
    final parsed = DateTime.tryParse(raw.toString());
    if (parsed == null) return '';
    final d = parsed.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year}';
  }

  void _toast(String message, {bool success = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: success ? Colors.green : Colors.redAccent,
        duration: const Duration(seconds: 2),
      ),
    );
  }
}
