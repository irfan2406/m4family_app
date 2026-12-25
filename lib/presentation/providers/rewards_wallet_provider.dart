import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m4_mobile/core/utils/points_history.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';

/// The redeemable points balance: `availablePoints` from GET
/// /api/rewards/wallet (backend, 24 Dec 2026), shown as POINTS on the
/// customer and investor Referral and Profile pages. Null while it loads or
/// when it cannot be read; each page then keeps its own earlier figure.
/// Dropped when no page shows it, so every open reads it again.
final rewardsWalletPointsProvider = FutureProvider.autoDispose<num?>((
  ref,
) async {
  try {
    final res = await ref.watch(apiClientProvider).getRewardsWallet();
    return PointsHistory.availablePointsFrom(res.data);
  } catch (_) {
    return null;
  }
});
