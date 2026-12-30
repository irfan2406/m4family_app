import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:m4_mobile/core/utils/image_variants.dart';
import 'package:m4_mobile/core/utils/ist_time.dart';
import 'package:m4_mobile/presentation/widgets/blur_placeholder.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/live_sync_provider.dart';
import 'package:m4_mobile/presentation/widgets/flat_documents.dart';

/// INVESTOR — MY PROPERTIES.
///
/// Two kinds of holding arrive in the same list:
///  - `kind: "stake"` — a project stake, with a flat `squareFeet` figure;
///  - `kind: "unit"`  — a flat allotted by the admin, whose details are NESTED
///    in `unit` (`unitNumber`, `tower`, `wing`, `floor`, `configuration`,
///    `carpetArea` / `saleableArea` / `area`).
///
/// Structure: a total area + property count card, one card per property with
/// labelled facts (only facts that exist — never a "—"), then, with two or
/// more properties, how the area splits between them.
///
/// An allotted flat's card also lists the documents the admin added to it
/// (holding `documents`: allotment letter, agreement, receipts…), and the page
/// reloads in place when the server reports a change to the investor's
/// bookings or documents.
///
/// Data is fetched live from `GET /api/investor/holdings`
/// (`apiClient.getInvestorHoldings()`), falling back to the legacy
/// `GET /api/investor/portfolio` so the screen never breaks. Response shapes
/// are parsed defensively (bare list, `{status, data}`, or `data.holdings`).
class InvestorPortfolioScreen extends ConsumerStatefulWidget {
  const InvestorPortfolioScreen({super.key});

  @override
  ConsumerState<InvestorPortfolioScreen> createState() =>
      _InvestorPortfolioScreenState();
}

class _InvestorPortfolioScreenState
    extends ConsumerState<InvestorPortfolioScreen> {
  /// Accent for this screen's own surfaces: brand green on cream, the light
  /// tagline green on dark. (M4Theme.premiumBlue is a legacy alias of gold.)
  static Color _accent(bool isDark) =>
      isDark ? M4Theme.taglineAccent : M4Theme.deepGreen;

  bool _isLoading = true;
  bool _hasError = false;

  List<dynamic> _holdings = [];
  double _totalArea = 0;

  @override
  void initState() {
    super.initState();
    _fetchPortfolio();
  }

  /// [silent]: a live update — the current cards stay up while it loads,
  /// and a failure keeps them instead of showing the error page.
  Future<void> _fetchPortfolio({bool silent = false}) async {
    if (mounted && !silent) {
      setState(() {
        _isLoading = true;
        _hasError = false;
      });
    }
    try {
      final apiClient = ref.read(apiClientProvider);
      List<dynamic>? holdings;
      Map<String, dynamic>? summary;

      // Stakes are denominated in square feet, so the holdings endpoint is
      // the source of truth. The legacy portfolio endpoint stays as a
      // fallback so the screen still renders if the new one is missing,
      // failing, or returns nothing list-shaped.
      try {
        final res = await apiClient.getInvestorHoldings();
        final parsed = _parseHoldingsBody(res.data);
        holdings = parsed.holdings;
        summary = parsed.summary;
      } catch (e) {
        debugPrint('Error fetching investor holdings: $e');
      }

      if (holdings == null) {
        final res = await apiClient.getInvestorPortfolio();
        final parsed = _parseHoldingsBody(res.data);
        holdings = parsed.holdings;
        summary = parsed.summary;
      }

      if (holdings == null) {
        if (mounted && !silent) setState(() => _hasError = true);
        return;
      }

      // Sum what is listed (stakes + allotted units) so the total always
      // matches the rows below; the server total is only a fallback.
      final summedArea = holdings.fold<double>(
        0,
        (sum, h) => sum + _squareFeet(h),
      );
      final serverArea = _num(summary, [
        'totalArea',
        'totalSquareFeet',
        'totalSqft',
      ]);

      if (mounted) {
        setState(() {
          _holdings = holdings!;
          _totalArea = summedArea > 0 ? summedArea : serverArea;
          _hasError = false;
        });
      }
    } catch (e) {
      debugPrint('Error fetching investor portfolio: $e');
      if (mounted && !silent) setState(() => _hasError = true);
    } finally {
      if (mounted && !silent) setState(() => _isLoading = false);
    }
  }

  void _goBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/investor/home');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? Colors.black : const Color(0xFFD4CFBC);
    // The admin added or removed a document, or changed a flat: the server's
    // bookings / documents topics (backend, 29 Dec 2026).
    listenForAdminChanges(ref, const {
      SyncTopic.bookings,
      SyncTopic.documents,
    }, () => _fetchPortfolio(silent: true));

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        // Edge-to-edge: content runs under the gesture bar so scrolling fills
        // the screen. Trailing padding keeps the last item reachable.
        bottom: false,
        child: Column(
          children: [
            _buildHeader(isDark),
            Expanded(child: _buildBody(isDark)),
          ],
        ),
      ),
    );
  }

  // ─── Header ────────────────────────────────────────────────────────────────
  Widget _buildHeader(bool isDark) {
    final textPrimary = isDark ? Colors.white : const Color(0xFF0C312B);
    final border = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: border)),
      ),
      child: Row(
        children: [
          _PressableScale(
            onTap: _goBack,
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.03)
                    : const Color(0xFFF4EFE3),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: border),
              ),
              child: Icon(
                LucideIcons.arrowLeft,
                size: 20,
                color: textPrimary.withValues(alpha: 0.6),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              'MY PROPERTIES',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.gelasio(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: textPrimary,
                letterSpacing: 0.5,
                height: 1,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Body states ─────────────────────────────────────────────────────────────
  Widget _buildBody(bool isDark) {
    if (_isLoading) {
      return Center(
        child: CircularProgressIndicator.adaptive(
          valueColor: AlwaysStoppedAnimation<Color>(
            M4Theme.loaderGreen(context),
          ),
        ),
      );
    }
    if (_hasError) {
      return _buildErrorState(isDark);
    }

    return RefreshIndicator.adaptive(
      color: M4Theme.loaderGreen(context),
      onRefresh: _fetchPortfolio,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 120),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_holdings.isEmpty)
              _buildEmptyState(isDark)
            else ...[
              _buildSummaryCard(isDark),
              const SizedBox(height: 14),
              ..._holdings.map((h) => _buildHoldingCard(h, isDark)),
              // One property is always 100%, so a split only says something
              // from the second property on (two flats in one property are
              // one row).
              if (_areaByProperty.length > 1 && _totalArea > 0) ...[
                const SizedBox(height: 8),
                _sectionLabel('AREA BY PROPERTY', isDark),
                const SizedBox(height: 16),
                _buildAllocationCard(isDark),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _sectionLabel(String text, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        text,
        style: GoogleFonts.gelasio(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: (isDark ? Colors.white : const Color(0xFF0C312B)).withValues(
            alpha: 0.5,
          ),
          letterSpacing: 3,
        ),
      ),
    );
  }

  // ─── Summary card ────────────────────────────────────────────────────────────
  Widget _buildSummaryCard(bool isDark) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        // Brand green on the cream theme; navy is the dark theme's surface.
        color: isDark ? const Color(0xFF141B3A) : M4Theme.deepGreen,
        border: Border.all(color: M4Theme.cream.withValues(alpha: 0.12)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_totalArea > 0)
            Expanded(
              flex: 3,
              child: _summaryStat('Total area', _formatArea(_totalArea)),
            ),
          if (_totalArea > 0) const SizedBox(width: 16),
          Expanded(
            flex: 2,
            child: _summaryStat('Properties', '${_holdings.length}'),
          ),
        ],
      ),
    );
  }

  Widget _summaryStat(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: M4Theme.cream.withValues(alpha: 0.75),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: M4Theme.cream,
            height: 1.2,
          ),
        ),
      ],
    );
  }

  // ─── Allocation breakdown ────────────────────────────────────────────────────
  Widget _buildAllocationCard(bool isDark) {
    final textPrimary = isDark ? Colors.white : const Color(0xFF0C312B);
    final muted = textPrimary.withValues(alpha: 0.5);
    final card = isDark
        ? Colors.white.withValues(alpha: 0.03)
        : const Color(0xFFF4EFE3);
    final border = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);

    // Bar + percentages are weighted by allotted area, not money.
    final rows = _areaByProperty;
    final total = rows.fold<double>(0, (sum, r) => sum + r.area);
    final palette = [
      _accent(isDark),
      isDark ? M4Theme.cream : M4Theme.taglineAccent,
      M4Theme.coral,
      M4Theme.figmaBody,
      M4Theme.darkMutedFg,
    ];

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: border),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Stacked allocation bar
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 10,
              child: Row(
                children: [
                  for (var i = 0; i < rows.length; i++)
                    Expanded(
                      flex: ((rows[i].area / (total <= 0 ? 1 : total)) * 1000)
                          .round()
                          .clamp(1, 1000),
                      child: Container(color: palette[i % palette.length]),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          for (var i = 0; i < rows.length; i++) ...[
            _allocationRow(
              rows[i],
              palette[i % palette.length],
              total,
              textPrimary,
              muted,
            ),
            if (i != rows.length - 1) const SizedBox(height: 14),
          ],
        ],
      ),
    );
  }

  /// The listed area per property, in the order the properties first appear:
  /// two flats (or a flat and a stake) in one property add up to one row. It
  /// listed every flat, so two flats in Clédor showed CLÉDOR twice. Grouped by
  /// the name the row shows, so a holding sent without the property's id still
  /// joins its property's row.
  List<({String name, double area})> get _areaByProperty {
    final rows = <String, ({String name, double area})>{};
    for (final h in _holdings) {
      final name = _projectName(h);
      final key = name.trim().toLowerCase();
      final before = rows[key];
      rows[key] = (
        name: before?.name ?? name,
        area: (before?.area ?? 0) + _squareFeet(h),
      );
    }
    return rows.values.toList();
  }

  Widget _allocationRow(
    ({String name, double area}) row,
    Color color,
    double total,
    Color textPrimary,
    Color muted,
  ) {
    final name = row.name;
    final area = row.area;
    final pct = total <= 0 ? 0.0 : (area / total) * 100;

    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            name.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: textPrimary,
              letterSpacing: 0.2,
            ),
          ),
        ),
        const SizedBox(width: 12),
        // Area share: square footage next to its percentage of the total.
        Flexible(
          child: Text(
            '${_formatArea(area)} · ${pct.toStringAsFixed(0)}%',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: muted,
            ),
          ),
        ),
      ],
    );
  }

  // ─── Holding card ────────────────────────────────────────────────────────────
  /// Compact, so about three properties fit on one screen: the whole 16:9
  /// picture beside the name, then the key facts in one strip. The card itself
  /// opens the property.
  Widget _buildHoldingCard(dynamic holding, bool isDark) {
    final ink = isDark ? Colors.white : M4Theme.deepGreen;
    final muted = ink.withValues(alpha: 0.65);
    final accent = isDark ? M4Theme.taglineAccent : M4Theme.figmaBody;
    final small = GoogleFonts.inter(
      fontSize: 12,
      fontWeight: FontWeight.w500,
      color: muted,
    );

    final facts = _facts(holding);
    final place = _placeLine(holding);
    final since = holding is Map ? _dateText(holding['purchaseDate']) : null;
    final sinceLabel = holding is Map && holding['kind'] == 'stake'
        ? 'Since'
        : 'Allotted on';
    final projectId = _projectId(holding);
    // Added by the admin, newest first. An allotted flat without any says
    // "No docs" beside its status, so the card stays as small as before.
    final docs = FlatDocument.listFrom(
      holding is Map ? holding['documents'] : null,
    );
    final noDocs = holding is Map && holding['kind'] == 'unit' && docs.isEmpty;

    final card = Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? Colors.white.withValues(alpha: 0.03) : M4Theme.cream,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: ink.withValues(alpha: 0.08)),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 128,
                  height: 72,
                  child: _buildImage(_firstImage(holding), isDark),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _projectName(holding).toUpperCase(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.gelasio(
                        fontSize: 17,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(LucideIcons.mapPin, size: 12, color: accent),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            place,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: small,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    // One line always (the tag shrinks a little when space
                    // is short), so the card never grows taller.
                    Row(
                      children: [
                        _StatusPill(status: _statusText(holding)),
                        if (noDocs) ...[
                          const SizedBox(width: 6),
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: NoDocumentsTag(ink: ink, accent: accent),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (facts.isNotEmpty) ...[
            const SizedBox(height: 10),
            _FactStrip(facts, isDark: isDark),
          ],
          // Always in place, taking no room when there are none, so an open
          // "View all" sheet hears when the admin removes the last one.
          SizedBox(height: docs.isEmpty ? 0 : 10),
          // A tap in here opens a document, never the property.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            // The same widgets with or without documents (a Container would
            // change shape), so the section and an open sheet stay connected.
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  top: docs.isEmpty
                      ? BorderSide.none
                      : BorderSide(color: ink.withValues(alpha: 0.08)),
                ),
              ),
              child: Padding(
                // 1 more on top for the line above.
                padding: docs.isEmpty
                    ? EdgeInsets.zero
                    : const EdgeInsets.fromLTRB(4, 9, 0, 0),
                child: FlatDocumentsSection(
                  key: ValueKey('docs-${_holdingKey(holding)}'),
                  documents: docs,
                  ink: ink,
                  accent: accent,
                  compact: true,
                  hideWhenEmpty: true,
                  sheetSubtitle: _docsSubtitle(holding),
                ),
              ),
            ),
          ),
          if (since != null || projectId != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (since != null) ...[
                  Icon(LucideIcons.calendar, size: 13, color: accent),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    since == null ? '' : '$sinceLabel $since',
                    style: small,
                  ),
                ),
                if (projectId != null) ...[
                  Text(
                    'View property',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(LucideIcons.chevronRight, size: 15, color: accent),
                ],
              ],
            ),
          ],
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: projectId == null
          ? card
          : _PressableScale(
              onTap: () => context.push('/investor/projects/$projectId'),
              child: card,
            ),
    );
  }

  Widget _buildImage(String? url, bool isDark) {
    final placeholderBg = (isDark ? Colors.white : const Color(0xFF0C312B))
        .withValues(alpha: 0.05);
    if (url == null || url.isEmpty) {
      return Container(
        color: placeholderBg,
        child: Icon(
          LucideIcons.building2,
          size: 28,
          color: (isDark ? Colors.white : const Color(0xFF0C312B)).withValues(
            alpha: 0.15,
          ),
        ),
      );
    }
    final apiClient = ref.read(apiClientProvider);
    return CachedNetworkImage(
      fadeInDuration: Duration.zero,
      fadeOutDuration: Duration.zero,
      memCacheWidth: 512,
      // The backend's card-size copy (image_variants.dart).
      imageUrl: sizedImageUrl(apiClient.resolveUrl(url), ImageSize.card),
      fit: BoxFit.cover,
      placeholder: (context, _) => blurPlaceholder(
        apiClient.resolveUrl(url),
        orElse: Container(color: placeholderBg),
      ),
      errorWidget: (context, _, __) => Container(
        color: placeholderBg,
        child: Icon(
          LucideIcons.building2,
          size: 28,
          color: (isDark ? Colors.white : const Color(0xFF0C312B)).withValues(
            alpha: 0.15,
          ),
        ),
      ),
    );
  }

  // ─── Empty / error states ────────────────────────────────────────────────────
  Widget _buildEmptyState(bool isDark) {
    final faint = (isDark ? Colors.white : const Color(0xFF0C312B)).withValues(
      alpha: 0.55,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 32),
      child: Center(
        child: Column(
          children: [
            Icon(LucideIcons.pieChart, size: 56, color: faint),
            const SizedBox(height: 20),
            Text(
              'NO PROPERTIES YET',
              style: GoogleFonts.gelasio(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: faint,
                letterSpacing: 2,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Properties allotted to you will appear here.',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: (isDark ? Colors.white : const Color(0xFF0C312B))
                    .withValues(alpha: 0.35),
              ),
            ),
            const SizedBox(height: 20),
            _PressableScale(
              onTap: () => context.go('/investor/projects'),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: isDark ? Colors.white : const Color(0xFF0C312B),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  'EXPLORE PROPERTIES',
                  style: GoogleFonts.gelasio(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? const Color(0xFF0C312B)
                        : const Color(0xFFF4EFE3),
                    letterSpacing: 2,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState(bool isDark) {
    final textPrimary = isDark ? Colors.white : const Color(0xFF0C312B);
    final muted = textPrimary.withValues(alpha: 0.5);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.alertTriangle, size: 48, color: muted),
            const SizedBox(height: 20),
            Text(
              'UNABLE TO LOAD PROPERTIES',
              style: GoogleFonts.gelasio(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: muted,
                letterSpacing: 2,
              ),
            ),
            const SizedBox(height: 20),
            _PressableScale(
              onTap: _fetchPortfolio,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: textPrimary,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  'RETRY',
                  style: GoogleFonts.gelasio(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? const Color(0xFF0C312B)
                        : const Color(0xFFF4EFE3),
                    letterSpacing: 2,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── Helpers ────────────────────────────────────────────────────────────────
  double _num(dynamic source, List<String> keys) {
    if (source is! Map) return 0;
    for (final k in keys) {
      final v = source[k];
      if (v is num) return v.toDouble();
      if (v is String && v.isNotEmpty) {
        final digits = v.replaceAll(RegExp(r'[^0-9.]'), '');
        final parsed = double.tryParse(digits);
        if (parsed != null && parsed > 0) return parsed;
      }
    }
    return 0;
  }

  /// Square footage of a holding: a stake's own figure, else the allotted
  /// flat's area (web order: carpet, then saleable, then the free-text area).
  double _squareFeet(dynamic h) {
    final own = _areaIn(h, [
      'squareFeet',
      'square_ft',
      'sqft',
      'areaSqft',
      'area',
    ]);
    if (own > 0 || h is! Map) return own;
    return _areaIn(h['unit'], ['carpetArea', 'saleableArea', 'area']);
  }

  /// First positive area among [keys], in square feet. Admins type some of
  /// these by hand ("1,250 sq. ft.", "45 m²"), so only the leading number is
  /// read and metric figures are converted.
  static double _areaIn(dynamic source, List<String> keys) {
    if (source is! Map) return 0;
    for (final k in keys) {
      final v = source[k];
      if (v is num && v > 0) return v.toDouble();
      if (v is! String) continue;
      final match = RegExp(r'\d[\d,]*(?:\.\d+)?').firstMatch(v);
      if (match == null) continue;
      final n = double.tryParse(match.group(0)!.replaceAll(',', '')) ?? 0;
      if (n <= 0) continue;
      final metric = RegExp(r'm²|sq\.?\s*m', caseSensitive: false).hasMatch(v);
      return metric ? n * 10.7639 : n;
    }
    return 0;
  }

  /// The facts shown on a property card, in reading order. Anything the admin
  /// has not filled in is left out rather than shown as an empty dash.
  List<_Fact> _facts(dynamic h) {
    if (h is! Map) return const [];
    String text(dynamic v) => (v ?? '').toString().trim();

    final unit = h['unit'] is Map ? h['unit'] as Map : const {};
    final isStake = h['kind'] == 'stake';
    final number = [
      unit['unitNumber'],
      h['unitNumber'],
      h['units'],
      h['quantity'],
    ].map(text).firstWhere((v) => v.isNotEmpty, orElse: () => '');
    final floor = text(unit['floor']);
    final area = _squareFeet(h);

    return [
      if (number.isNotEmpty)
        _Fact('Unit', number)
      else if (isStake)
        const _Fact('Holding', 'Project stake'),
      if (floor.isNotEmpty) _Fact('Floor', floor == '0' ? 'Ground' : floor),
      if (text(unit['configuration']).isNotEmpty)
        _Fact('Type', text(unit['configuration'])),
      if (area > 0) _Fact('Area', _formatArea(area)),
    ];
  }

  /// Which holding a card shows, so its documents never pass to another
  /// card when the list changes order.
  String _holdingKey(dynamic h) {
    if (h is! Map) return '';
    final unit = h['unit'] is Map ? h['unit'] as Map : const {};
    return '${h['_id'] ?? h['id'] ?? unit['_id'] ?? unit['id'] ?? ''}'
        ':${_projectId(h) ?? ''}:${unit['unitNumber'] ?? ''}';
  }

  /// Under the documents sheet's heading: "SKAI · Unit 1203".
  String _docsSubtitle(dynamic h) {
    final unit = h is Map && h['unit'] is Map ? h['unit'] as Map : const {};
    final number = (unit['unitNumber'] ?? '').toString().trim();
    return [
      _projectName(h),
      if (number.isNotEmpty) 'Unit $number',
    ].where((v) => v.trim().isNotEmpty).join(' · ');
  }

  /// "Mazgaon · Tower A · Wing B"; the parts the admin left empty are skipped.
  String _placeLine(dynamic h) {
    final unit = h is Map && h['unit'] is Map ? h['unit'] as Map : const {};
    String part(String word, dynamic raw) {
      final v = (raw ?? '').toString().trim();
      if (v.isEmpty || v.toLowerCase().contains(word.toLowerCase())) return v;
      return '$word\u00A0$v'; // never split "Wing B" over two lines
    }

    return [
      _location(h),
      part('Tower', unit['tower']),
      part('Wing', unit['wing']),
    ].where((v) => v.isNotEmpty).join(' · ');
  }

  /// "15 Dec 2026" in India time, or null when missing / unreadable.
  static String? _dateText(dynamic raw) {
    final s = (raw ?? '').toString().trim();
    final parsed = DateTime.tryParse(s);
    if (parsed == null) return null;
    // A bare date has no time zone to convert.
    final day = s.length <= 10 ? parsed : istWallClock(parsed);
    return DateFormat('d MMM yyyy').format(day);
  }

  /// An allotted flat reads "Allotted" (as on the web) instead of the
  /// backend's generic "Active".
  String _statusText(dynamic h) {
    final status = (h is Map ? h['status'] ?? '' : '').toString().trim();
    if (h is Map &&
        h['kind'] == 'unit' &&
        (status.isEmpty || status.toLowerCase() == 'active')) {
      return 'Allotted';
    }
    return status.isEmpty ? 'Active' : status;
  }

  String? _projectId(dynamic h) {
    final project = h is Map ? h['project'] : null;
    if (project is! Map) return null;
    final id = (project['id'] ?? project['_id'] ?? '').toString().trim();
    return id.isEmpty ? null : id;
  }

  /// Thousands-grouped square footage, e.g. `1,250 SQ FT`.
  String _formatArea(double area) {
    if (area <= 0) return '—';
    return '${NumberFormat('#,##0').format(area)} sq ft';
  }

  /// Extracts the holdings list (and summary map, when present) from an
  /// investor response envelope: a bare list, `{status, data}`, or
  /// `data.holdings`-style nesting. A map-shaped payload without a list means
  /// "nothing held" (empty list), not an error; null means the body was
  /// unusable (`status: false` or no recognizable shape) so the caller can
  /// fall back to the legacy endpoint.
  ({List<dynamic>? holdings, Map<String, dynamic>? summary}) _parseHoldingsBody(
    dynamic body,
  ) {
    if (body is List) return (holdings: body, summary: null);
    if (body is Map) {
      if (body['status'] == false) return (holdings: null, summary: null);
      final dynamic data = body['data'] ?? body;
      if (data is List) return (holdings: data, summary: null);
      if (data is Map) {
        final summary = Map<String, dynamic>.from(data);
        final dynamic list =
            data['holdings'] ??
            data['investments'] ??
            data['items'] ??
            data['portfolio'];
        return (holdings: list is List ? list : <dynamic>[], summary: summary);
      }
    }
    return (holdings: null, summary: null);
  }

  String _projectName(dynamic h) {
    if (h is! Map) return 'Investment';
    final project = h['project'];
    if (project is Map) {
      final t = project['title'] ?? project['name'];
      if (t != null && t.toString().isNotEmpty) return t.toString();
    }
    final direct = h['projectName'] ?? h['title'] ?? h['name'];
    if (direct != null && direct.toString().isNotEmpty)
      return direct.toString();
    return 'Investment';
  }

  String _location(dynamic h) {
    if (h is! Map) return 'Developing Area';
    final project = h['project'];
    if (project is Map) {
      final loc = project['location'];
      if (loc is Map && loc['name'] != null) return loc['name'].toString();
      if (loc is String && loc.isNotEmpty) return loc;
    }
    final loc = h['location'];
    if (loc is Map && loc['name'] != null) return loc['name'].toString();
    if (loc is String && loc.isNotEmpty) return loc;
    return 'Developing Area';
  }

  String? _firstImage(dynamic holding) {
    if (holding is! Map) return null;
    // The project's Master Image (`heroImage`) leads. The old `coverImage` /
    // `thumbnail` fields held demo stock photos and have been removed.
    final candidates = [holding['heroImage'], holding['image']];
    for (final c in candidates) {
      if (c is String && c.isNotEmpty) return c;
    }
    final project = holding['project'];
    if (project is Map) {
      final pc = [project['heroImage'], project['image']];
      for (final c in pc) {
        if (c is String && c.isNotEmpty) return c;
      }
      final images = project['images'];
      if (images is List && images.isNotEmpty) {
        final first = images.first;
        if (first is String && first.isNotEmpty) return first;
        if (first is Map && first['url'] is String) {
          return first['url'] as String;
        }
      }
    }
    final images = holding['images'];
    if (images is List && images.isNotEmpty) {
      final first = images.first;
      if (first is String && first.isNotEmpty) return first;
      if (first is Map && first['url'] is String) return first['url'] as String;
    }
    return null;
  }
}

// ─── Reusable widgets ──────────────────────────────────────────────────────────

class _PressableScale extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  const _PressableScale({required this.child, required this.onTap});

  @override
  State<_PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<_PressableScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1.0,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final String status;
  const _StatusPill({required this.status});

  @override
  Widget build(BuildContext context) {
    final s = status.toLowerCase();
    final positive =
        s.contains('active') ||
        s.contains('allotted') ||
        s.contains('ready') ||
        s.contains('confirmed') ||
        s.contains('completed');
    final color = positive ? M4Theme.deepGreen : M4Theme.coral;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        status.toUpperCase(),
        style: GoogleFonts.inter(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: M4Theme.cream,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

class _Fact {
  final String label;
  final String value;
  const _Fact(this.label, this.value);
}

/// A property's key facts side by side, split by hairlines.
class _FactStrip extends StatelessWidget {
  final List<_Fact> facts;
  final bool isDark;
  const _FactStrip(this.facts, {required this.isDark});

  @override
  Widget build(BuildContext context) {
    final ink = isDark ? Colors.white : M4Theme.deepGreen;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: ink.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(12),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, fact) in facts.indexed) ...[
              if (i > 0)
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: ink.withValues(alpha: 0.1),
                ),
              Expanded(
                // The area ("1,250 sq ft") is the longest value.
                flex: fact.label == 'Area' ? 4 : 3,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Column(
                    children: [
                      _line(fact.label, 11, FontWeight.w500, ink, 0.65),
                      const SizedBox(height: 2),
                      _line(fact.value, 14, FontWeight.w700, ink, 1),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// One line that shrinks rather than being cut off.
  Widget _line(String s, double size, FontWeight w, Color ink, double alpha) =>
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          s,
          maxLines: 1,
          style: GoogleFonts.inter(
            fontSize: size,
            fontWeight: w,
            color: ink.withValues(alpha: alpha),
          ),
        ),
      );
}
