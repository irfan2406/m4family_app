import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/core/utils/points_history.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/widgets/min_tap_area.dart';
import 'package:m4_mobile/presentation/widgets/points_history_tile.dart';

/// Every line of a customer's or investor's points history: points earned,
/// points used and each reward asked for, with the admin's answer. Opened by
/// SEE ALL on the Referral page, and by a points or redemption notification.
///
/// It loads on its own (so a notification can open it straight away) from
/// the same lists the Referral page uses: the customer dashboard's
/// transactions or the investor's `/api/rewards/transactions`, plus
/// `/api/rewards/redemptions`.
class PointsHistoryScreen extends ConsumerStatefulWidget {
  const PointsHistoryScreen({super.key, required this.investor});

  final bool investor;

  /// Where each portal's page lives.
  static const customerPath = '/profile/referral/points';
  static const investorPath = '/investor/referral/points';

  @override
  ConsumerState<PointsHistoryScreen> createState() =>
      _PointsHistoryScreenState();
}

class _PointsHistoryScreenState extends ConsumerState<PointsHistoryScreen> {
  List<PointsEntry> _entries = const [];
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    // Both at once; null = that list could not be loaded.
    final lists = await Future.wait([_transactions(), _redemptions()]);
    final transactions = lists[0];
    final redemptions = lists[1];
    if (!mounted) return;
    setState(() {
      _entries = PointsHistory.build(
        transactions: transactions ?? const [],
        redemptions: redemptions ?? const [],
      );
      _failed = transactions == null && redemptions == null;
      _loading = false;
    });
  }

  /// Every points line: GET /api/rewards/transactions for both portals
  /// (backend, 24 Dec 2026). A customer falls back to the Referral
  /// dashboard's lines, which are only the latest 10, if it fails.
  Future<List<dynamic>?> _transactions() async {
    final api = ref.read(apiClientProvider);
    try {
      final res = await api.getRewardTransactions();
      if (res.data is Map && res.data['status'] == true) {
        return PointsHistory.listFrom(res.data);
      }
    } catch (_) {}
    try {
      if (!widget.investor) {
        final res = await api.getReferralDashboard();
        final data = res.data is Map && res.data['status'] == true
            ? res.data['data']
            : null;
        if (data is Map) {
          final t = data['transactions'];
          return t is List ? t : const [];
        }
      }
    } catch (_) {}
    return null;
  }

  Future<List<dynamic>?> _redemptions() async {
    try {
      final res = await ref.read(apiClientProvider).getRedemptions();
      if (res.data is Map && res.data['status'] == true) {
        return PointsHistory.listFrom(res.data);
      }
    } catch (_) {}
    return null;
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(widget.investor ? '/investor/referral' : '/profile/referral');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final investor = widget.investor;
    final ink = investor
        ? (isDark ? Colors.white : const Color(0xFF0C312B))
        : theme.colorScheme.onSurface;
    final background = investor
        ? (isDark ? Colors.black : const Color(0xFFD4CFBC))
        : theme.scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _header(ink),
            Expanded(
              child: _loading
                  ? Center(
                      child: CircularProgressIndicator.adaptive(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          M4Theme.loaderGreen(context),
                        ),
                      ),
                    )
                  : RefreshIndicator.adaptive(
                      onRefresh: _load,
                      color: M4Theme.loaderGreen(context),
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(
                          24,
                          12,
                          24,
                          32 + MediaQuery.paddingOf(context).bottom,
                        ),
                        children: _entries.isEmpty
                            ? [_empty(ink)]
                            : [
                                for (final e in _entries)
                                  PointsHistoryTile(
                                    entry: e,
                                    investor: investor,
                                  ),
                              ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(Color ink) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(17, 13, 24, 13),
      child: Row(
        children: [
          MinTapArea(
            label: 'Back',
            onTap: _back,
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: ink.withValues(alpha: 0.05),
                shape: BoxShape.circle,
                border: Border.all(color: ink.withValues(alpha: 0.1)),
              ),
              child: Icon(
                widget.investor
                    ? LucideIcons.arrowLeft
                    : LucideIcons.chevronLeft,
                color: ink,
                size: 16,
              ),
            ),
          ),
          Expanded(
            child: Text(
              'POINT HISTORY',
              textAlign: TextAlign.center,
              style: GoogleFonts.gelasio(
                color: ink,
                fontSize: widget.investor ? 16 : 14,
                fontWeight: FontWeight.w700,
                letterSpacing: widget.investor ? 1.5 : 2,
              ),
            ),
          ),
          // Balances the back button so the title stays centred.
          const SizedBox(width: 41),
        ],
      ),
    );
  }

  Widget _empty(Color ink) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 60),
      child: Column(
        children: [
          Text(
            _failed ? "COULDN'T LOAD YOUR HISTORY" : 'NO RECENT HISTORY',
            textAlign: TextAlign.center,
            style: GoogleFonts.gelasio(
              color: ink.withValues(alpha: 0.72),
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 2,
            ),
          ),
          if (_failed) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: () {
                setState(() => _loading = true);
                _load();
              },
              child: Text(
                'TRY AGAIN',
                style: GoogleFonts.gelasio(
                  color: ink,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
