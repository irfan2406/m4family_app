import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:m4_mobile/core/utils/image_variants.dart';
import 'package:dio/dio.dart';

class ReferralRedeemScreen extends ConsumerStatefulWidget {
  final double walletBalance;

  const ReferralRedeemScreen({super.key, required this.walletBalance});

  @override
  ConsumerState<ReferralRedeemScreen> createState() =>
      _ReferralRedeemScreenState();
}

class _ReferralRedeemScreenState extends ConsumerState<ReferralRedeemScreen> {
  String? _selectedOption;
  bool _isLoading = false;

  /// Catalog from GET /api/rewards/catalog — the list the web's "REDEMPTION
  /// CATALOG" renders. Only these rewards can be redeemed: each request goes
  /// to the admin for approval.
  List<dynamic> _rewards = [];
  bool _loadingCatalog = true;
  bool _catalogFailed = false;

  /// `availablePoints` from GET /api/rewards/wallet, the figure the server
  /// checks a redemption against (as on the website). Null until it answers;
  /// the balance the Referral page passed in is shown meanwhile.
  double? _balance;

  double get _wallet => _balance ?? widget.walletBalance;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await Future.wait([_fetchCatalog(), _fetchWallet()]);
    if (mounted) setState(() => _loadingCatalog = false);
  }

  Future<void> _fetchWallet() async {
    try {
      final res = await ref.read(apiClientProvider).getRewardsWallet();
      final data = res.data is Map && res.data['status'] == true
          ? res.data['data']
          : null;
      if (data is Map) {
        final v = data['availablePoints'];
        final n = v is num ? v : num.tryParse('${v ?? ''}');
        if (n != null) _balance = n.toDouble();
      }
    } catch (_) {
      // Keep the balance the Referral page passed in.
    }
  }

  List<dynamic>? _extractList(dynamic body) {
    if (body is List) return body;
    if (body is Map) {
      for (final k in ['data', 'rewards', 'items', 'results', 'catalog']) {
        final v = body[k];
        if (v is List) return v;
      }
    }
    return null;
  }

  Future<void> _fetchCatalog() async {
    try {
      final res = await ref.read(apiClientProvider).getRewardsCatalog();
      final list = _extractList(res.data);
      // Only a real reward id from the catalog can be redeemed (backend,
      // 24 Dec 2026), so an entry without one is not offered.
      if (list != null) {
        _rewards = list.where((r) => _rs(r, ['_id', 'id']).isNotEmpty).toList();
      }
      _catalogFailed = false;
    } catch (e) {
      debugPrint('Reward catalog unavailable: $e');
      _catalogFailed = _rewards.isEmpty;
    }
  }

  // The catalog payload is authored in the CMS, so field names are read
  // leniently rather than assumed.
  String _rs(dynamic reward, List<String> keys, [String fallback = '']) {
    if (reward is! Map) return fallback;
    for (final k in keys) {
      final v = reward[k];
      if (v == null) continue;
      final s = v.toString().trim();
      if (s.isNotEmpty && s != 'null') return s;
    }
    return fallback;
  }

  int _rewardPoints(dynamic reward) {
    // `requiredPoints` is what the catalog actually returns; the rest are
    // kept as fallbacks in case the CMS shape changes.
    final raw = _rs(reward, [
      'requiredPoints',
      'points',
      'pointsCost',
      'pointsRequired',
      'cost',
      'price',
    ], '0');
    return int.tryParse(raw.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
  }

  /// Stock is optional — null means the CMS did not publish a count.
  int? _rewardStock(dynamic reward) {
    final raw = _rs(reward, ['stock', 'stockLeft', 'quantity', 'available']);
    if (raw.isEmpty) return null;
    return int.tryParse(raw.replaceAll(RegExp(r'[^0-9]'), ''));
  }

  String _rewardImage(dynamic reward) {
    var url = _rs(reward, ['image', 'imageUrl', 'thumbnail', 'photo']);
    if (url.isEmpty && reward is Map) {
      final imgs = reward['images'];
      if (imgs is List && imgs.isNotEmpty) url = imgs.first.toString();
    }
    if (url.isEmpty) return '';
    return ref.read(apiClientProvider).resolveUrl(url);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            LucideIcons.chevronLeft,
            color: isDark ? Colors.white : const Color(0xFF0C312B),
          ),
          onPressed: () => Navigator.pop(context),
        ),
        // Web parity: title with a "CONVERT YOUR POINTS" sub-line.
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'REDEEM REWARDS',
              style: GoogleFonts.gelasio(
                textStyle: const TextStyle(inherit: true),
                color: isDark ? Colors.white : const Color(0xFF0C312B),
                fontSize: 14,
                fontWeight: FontWeight.w700,
                letterSpacing: 2,
              ),
            ),
          ],
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 16),
            _buildWalletCard(isDark),
            const SizedBox(height: 24),
            Text(
              'REDEMPTION CATALOG',
              style: GoogleFonts.gelasio(
                textStyle: const TextStyle(inherit: true),
                color: (isDark ? Colors.white : const Color(0xFF155A4F))
                    .withOpacity(0.75),
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 2,
              ),
            ),
            const SizedBox(height: 16),
            if (_loadingCatalog)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                ),
              )
            else if (_rewards.isNotEmpty)
              ..._rewards.map((r) => _buildRewardCard(r, isDark))
            else
              // Nothing to redeem (the website shows the same line). The old
              // fixed options sent points the admin never saw.
              _buildEmptyCatalog(isDark),
            const SizedBox(height: 24),
            _buildConfirmButton(isDark),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  Widget _buildWalletCard(bool isDark) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(30),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF141B3A) : const Color(0xFFF4EFE3),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: (isDark ? Colors.white : const Color(0xFF0C312B)).withOpacity(
            0.05,
          ),
        ),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withOpacity(0.05),
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                ),
              ],
      ),
      // Web parity: a large gift glyph watermarked behind the balance.
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            right: -10,
            child: Icon(
              LucideIcons.gift,
              size: 110,
              color: (isDark ? Colors.white : const Color(0xFF0C312B))
                  .withOpacity(0.05),
            ),
          ),
          Column(
            children: [
              Text(
                'YOUR WALLET BALANCE',
                style: GoogleFonts.gelasio(
                  textStyle: const TextStyle(inherit: true),
                  color: isDark ? Colors.white24 : const Color(0x420C312B),
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    _wallet.toStringAsFixed(0),
                    style: GoogleFonts.gelasio(
                      textStyle: const TextStyle(inherit: true),
                      color: isDark ? Colors.white : const Color(0xFF0C312B),
                      fontSize: 48,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'PTS',
                    style: GoogleFonts.inter(
                      textStyle: const TextStyle(inherit: true),
                      color: isDark ? Colors.white38 : const Color(0xFF155A4F),
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── Catalog reward (web parity: thumbnail, copy, points badge, stock) ──
  Widget _buildRewardCard(dynamic reward, bool isDark) {
    final id = _rs(reward, ['_id', 'id']);
    final title = _rs(reward, ['title', 'name'], 'REWARD');
    final desc = _rs(reward, ['description', 'subtitle', 'desc']);
    final points = _rewardPoints(reward);
    final stock = _rewardStock(reward);
    final image = _rewardImage(reward);

    final ink = isDark ? Colors.white : const Color(0xFF0C312B);
    final muted = isDark ? Colors.white38 : const Color(0xFF155A4F);
    final isSelected = _selectedOption == id;
    final affordable = points <= _wallet;

    return GestureDetector(
      onTap: () => setState(() => _selectedOption = id),
      child: Container(
        margin: const EdgeInsets.only(bottom: 15),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF141B3A) : const Color(0xFFF4EFE3),
          borderRadius: BorderRadius.circular(25),
          border: Border.all(
            color: isSelected ? ink : ink.withOpacity(0.05),
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                width: 64,
                height: 64,
                child: image.isEmpty
                    ? Container(
                        color: ink.withOpacity(0.05),
                        child: Icon(
                          LucideIcons.package,
                          size: 22,
                          color: muted,
                        ),
                      )
                    : CachedNetworkImage(
                        fadeInDuration: Duration.zero,
                        fadeOutDuration: Duration.zero,
                        // The small tile's copy (image_variants.dart).
                        imageUrl: sizedImageUrl(image, ImageSize.thumb),
                        fit: BoxFit.cover,
                        memCacheWidth: 200,
                        placeholder: (c, u) =>
                            Container(color: ink.withOpacity(0.05)),
                        errorWidget: (c, u, e) => Container(
                          color: ink.withOpacity(0.05),
                          child: Icon(
                            LucideIcons.package,
                            size: 22,
                            color: muted,
                          ),
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      textStyle: const TextStyle(inherit: true),
                      color: ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (desc.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      desc,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        textStyle: const TextStyle(inherit: true),
                        color: muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                  if (stock != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'STOCK: $stock LEFT',
                      style: GoogleFonts.inter(
                        textStyle: const TextStyle(inherit: true),
                        color: muted,
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: ink.withOpacity(0.04),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: ink.withOpacity(0.12)),
              ),
              child: Text(
                '$points pts',
                style: GoogleFonts.inter(
                  textStyle: const TextStyle(inherit: true),
                  color: affordable ? ink : const Color(0xFFC65B46),
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The website's line when there is nothing to redeem, with TRY AGAIN
  /// when the catalog could not be loaded.
  Widget _buildEmptyCatalog(bool isDark) {
    final ink = isDark ? Colors.white : const Color(0xFF155A4F);
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 8, 2, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _catalogFailed
                ? "Couldn't load the rewards. Please check your internet and try again."
                : 'No physical catalog items available at the moment.',
            style: GoogleFonts.inter(
              textStyle: const TextStyle(inherit: true),
              color: ink.withOpacity(0.75),
              fontSize: 11,
              fontStyle: FontStyle.italic,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (_catalogFailed) ...[
            const SizedBox(height: 4),
            TextButton(
              onPressed: () {
                setState(() => _loadingCatalog = true);
                _load();
              },
              child: Text(
                'TRY AGAIN',
                style: GoogleFonts.gelasio(
                  textStyle: const TextStyle(inherit: true),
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

  /// Redeems the chosen reward the way the website does: the server makes a
  /// request that the admin approves or rejects.
  Future<void> _confirm() async {
    final selected = _rewards.firstWhere(
      (r) => _rs(r, ['_id', 'id']) == _selectedOption,
      orElse: () => null,
    );
    if (selected == null) {
      _toast('Please select a redemption item');
      return;
    }
    final points = _rewardPoints(selected);
    if (points <= 0) {
      _toast('Invalid redemption points amount');
      return;
    }
    // Only against the server's own figure; without it the server decides.
    final balance = _balance;
    if (balance != null && points > balance) {
      _toast('Insufficient points balance in your wallet');
      return;
    }
    setState(() => _isLoading = true);
    try {
      final response = await ref
          .read(apiClientProvider)
          .redeemReward(rewardId: _selectedOption!, points: points);
      if (!mounted) return;
      if (response.data is Map && response.data['status'] == true) {
        final title = _rs(selected, ['title', 'name'], 'your reward');
        _toast('Request for $title sent for approval.', success: true);
        // true: the Referral page reloads its balance and history.
        Navigator.pop(context, true);
      } else {
        _toast(_serverMessage(response.data) ?? 'Redemption failed');
        _refreshAfterRefusal();
      }
    } catch (e) {
      var message =
          'Failed to process redemption request. Please try again later.';
      if (e is DioException) {
        message = _serverMessage(e.response?.data) ?? message;
        if (e.response != null) _refreshAfterRefusal();
      }
      if (mounted) _toast(message);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// The server prices each reward itself and refuses a stale price ("This
  /// reward costs 1,000 points. Please open the list again and retry."), so
  /// after a refusal the list and the balance are read again. The chosen
  /// reward stays chosen while it is still offered.
  Future<void> _refreshAfterRefusal() async {
    await Future.wait([_fetchCatalog(), _fetchWallet()]);
    if (!mounted) return;
    setState(() {
      final offered = _rewards.any(
        (r) => _rs(r, ['_id', 'id']) == _selectedOption,
      );
      if (!offered) _selectedOption = null;
    });
  }

  /// The server's own reason, e.g. "This reward is currently out of stock."
  String? _serverMessage(dynamic body) {
    if (body is! Map) return null;
    final m = body['message']?.toString().trim() ?? '';
    return m.isEmpty ? null : m;
  }

  void _toast(String message, {bool success = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: success
            ? const Color(0xFF163A2C)
            : const Color(0xFFC65B46),
        content: Text(message),
      ),
    );
  }

  Widget _buildConfirmButton(bool isDark) {
    // A catalog reward carries its own fixed cost, so no amount is typed.
    final isEnabled =
        _selectedOption != null && _rewards.isNotEmpty && !_isLoading;
    return GestureDetector(
      onTap: isEnabled ? _confirm : null,
      child: Opacity(
        opacity: isEnabled ? 1.0 : 0.5,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 20),
          decoration: BoxDecoration(
            color: isDark ? Colors.white : const Color(0xFF0C312B),
            borderRadius: BorderRadius.circular(15),
          ),
          alignment: Alignment.center,
          child: _isLoading
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator.adaptive(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      isDark ? Colors.black : const Color(0xFFF4EFE3),
                    ),
                  ),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      LucideIcons.gift,
                      color: isDark
                          ? const Color(0xFF0C312B)
                          : const Color(0xFFF4EFE3),
                      size: 16,
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.center,
                        child: Text(
                          'CONFIRM REDEMPTION',
                          style: GoogleFonts.gelasio(
                            textStyle: const TextStyle(inherit: true),
                            color: isDark
                                ? const Color(0xFF0C312B)
                                : const Color(0xFFF4EFE3),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 2,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
