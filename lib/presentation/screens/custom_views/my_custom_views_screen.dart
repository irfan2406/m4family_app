import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:m4_mobile/presentation/widgets/main_shell.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/allotted_units_provider.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/custom_views_provider.dart';
import 'package:m4_mobile/presentation/providers/my_custom_views_provider.dart';
import 'package:m4_mobile/presentation/widgets/flat_locked_dialog.dart';
import 'package:m4_mobile/presentation/widgets/ios/ios_dialogs.dart';
import 'package:m4_mobile/core/utils/selection_display.dart';
import 'package:m4_mobile/core/utils/image_variants.dart';
import 'package:m4_mobile/presentation/widgets/blur_placeholder.dart';
import 'package:m4_mobile/presentation/widgets/min_tap_area.dart';
import 'package:m4_mobile/presentation/widgets/shell_back.dart';

// Web parity: the Portfolio Suite uses an orange accent (title highlight,
// active tab, section icons) instead of the neutral foreground colour.
// Portfolio accent: M4 deep green (was coral, which read as off-brand orange
// against the cream page and the bright hero photo).
const Color _kPortfolioOrange = Color(0xFF0C312B);

class MyCustomViewsScreen extends ConsumerStatefulWidget {
  const MyCustomViewsScreen({super.key});

  @override
  ConsumerState<MyCustomViewsScreen> createState() =>
      _MyCustomViewsScreenState();
}

/// Flats (or records) whose want-change answer is on its way, so quick
/// repeated taps ask the server once.
final Set<String> _checking = {};

/// What was already saved for [unit], read fresh from GET
/// /api/custom-views/my (so a change saved a moment ago is the one brought
/// back). Null when nothing was saved or it cannot be read; never throws.
Future<Map<String, dynamic>?> _savedChoicesFor(ApiClient api, Map unit) async {
  try {
    final res = await api.getMyCustomViews();
    final data = res.data;
    return savedSelectionsForFlat(data is Map ? data['data'] : data, unit);
  } catch (_) {
    return null;
  }
}

class _MyCustomViewsScreenState extends ConsumerState<MyCustomViewsScreen> {
  int _activeTab = 0; // 0 for Selection, 1 for History
  String _historyQuery = ''; // Web parity: history search-by-project-or-id

  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(myCustomViewsProvider.notifier).fetchAll());
    // The admin's picture (customization_my_views_image) is re-read on every
    // open, like the other Custom Views pages, so a copy fetched earlier this
    // session is not reused. While open, LiveSyncScope re-reads it within
    // about 10 s of an admin change. A first open just loads it once.
    if (ref.exists(customizationPageProvider)) {
      Future.microtask(() {
        if (mounted) ref.invalidate(customizationPageProvider);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(myCustomViewsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // The admin's Custom Views limits, loaded ahead of a tap.
    ref.listen(customViewsLimitsProvider, (_, _) {});

    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          _buildSliverAppBar(context, isDark),
          SliverToBoxAdapter(child: _buildHero(context)),
          SliverToBoxAdapter(child: _buildOverview(context)),
          SliverToBoxAdapter(child: _buildTabSwitcher(context, isDark)),

          SliverPadding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 120),
            sliver: _activeTab == 0
                ? _buildUnitsList(state, isDark)
                : _buildHistoryList(state, isDark),
          ),
        ],
      ),
    );
  }

  Widget _buildSliverAppBar(BuildContext context, bool isDark) {
    return SliverAppBar(
      floating: true,
      pinned: true,
      elevation: 0,
      // Web parity: header is left-aligned (title right after the back button).
      centerTitle: false,
      titleSpacing: 8,
      // Solid: at 80% the page showed through it, and behind the phone's
      // time and battery icons, while scrolling.
      backgroundColor: Theme.of(context).colorScheme.surface,
      surfaceTintColor: Colors.transparent,
      leadingWidth: 60,
      // A 48dp tap area round the same 40dp box (the slot is 60 wide).
      leading: Center(
        child: MinTapArea(
          label: 'Back',
          // Pushed (from profile / menu) → pop the route; if it's shown as a
          // shell tab instead, fall back to switching to the Profile tab.
          onTap: () {
            if (context.canPop()) {
              context.pop();
            } else if (!ShellBackScope.goBack(context)) {
              // A tab: back to the page it was opened from.
              ref.read(navigationProvider.notifier).state = 3;
            }
          },
          // Web parity: back button in a rounded bordered card box.
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Theme.of(context).colorScheme.onSurface.withOpacity(0.1),
              ),
            ),
            child: const Icon(LucideIcons.arrowLeft, size: 20),
          ),
        ),
      ),
      title: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Web parity: "Personalisation Suite" title + "Portfolio Dashboard"
          // subtitle with a paint-bucket icon.
          Text(
            'CUSTOM VIEWS',
            style: GoogleFonts.inter(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.5,
            ),
          ),
        ],
      ),
    );
  }

  // The app's own picture (the website's /assets/custom_view_1.png): shown
  // when the admin has set none, or theirs fails to load.
  Widget _bundledHero() => Image.asset(
    'assets/custom_view_1.png',
    fit: BoxFit.cover,
    errorBuilder: (context, error, stackTrace) => Container(
      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.05),
    ),
  );

  Widget _buildHero(BuildContext context) {
    // Admin Panel > Custom Views > My Custom Views picture
    // (customization_my_views_image in GET /api/config).
    final pageAsync = ref.watch(customizationPageProvider);
    final adminImage = pageAsync.valueOrNull?.myViewsImage ?? '';
    final Widget picture;
    if (adminImage.isNotEmpty) {
      picture = CachedNetworkImage(
        // The backend's 1920 px copy (image_variants.dart).
        imageUrl: sizedImageUrl(adminImage, ImageSize.large),
        fit: BoxFit.cover,
        fadeInDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        placeholder: (context, url) => blurPlaceholder(
          adminImage,
          orElse: Container(
            color: Theme.of(context).colorScheme.onSurface
                .withValues(alpha: 0.05),
          ),
        ),
        errorWidget: (context, url, error) => _bundledHero(),
      );
    } else if (!pageAsync.hasValue) {
      // A plain tint for the first load, so the app's picture doesn't flash
      // before the admin's.
      picture = Container(
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.05),
      );
    } else {
      picture = _bundledHero();
    }
    return Container(
      height: 240,
      width: double.infinity,
      margin: const EdgeInsets.all(24),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(40),
        child: Stack(
          fit: StackFit.expand,
          children: [
            picture,
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(40),
                // Web parity: light overlay — transparent (top) -> white (bottom)
                // matches `bg-gradient-to-t from-background via-background/20 to-transparent`.
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.white.withOpacity(0.15),
                    Colors.white.withOpacity(0.88),
                  ],
                  stops: const [0.0, 0.5, 1.0],
                ),
              ),
              // Text overlay removed — the hero shows a clean image only.
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOverview(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionTitle(title: 'OVERVIEW'),
          const SizedBox(height: 12),
          Text(
            'Automatic reflection of your purchased units from the M4 Admin Panel. Select a unit below to start or manage your bespoke interior customizations.',
            style: GoogleFonts.inter(
              fontSize: 13,
              height: 1.6,
              fontWeight: FontWeight.w500,
              color: Theme.of(context).colorScheme.onSurface.withOpacity(0.6),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabSwitcher(BuildContext context, bool isDark) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 40, 24, 8),
      child: Container(
        height: 60,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withOpacity(0.05)
              : Colors.black.withOpacity(0.03),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          children: [
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _activeTab = 0),
                child: Container(
                  decoration: BoxDecoration(
                    color: _activeTab == 0
                        ? _kPortfolioOrange
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    'SELECTION',
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1,
                      color: _activeTab == 0
                          ? Colors.white
                          : Theme.of(
                              context,
                            ).colorScheme.onSurface.withOpacity(0.68),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _activeTab = 1),
                child: Container(
                  decoration: BoxDecoration(
                    color: _activeTab == 1
                        ? _kPortfolioOrange
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    'HISTORY',
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1,
                      color: _activeTab == 1
                          ? Colors.white
                          : Theme.of(
                              context,
                            ).colorScheme.onSurface.withOpacity(0.68),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUnitsList(MyCustomViewsState state, bool isDark) {
    if (state.isLoadingUnits) {
      return const SliverFillRemaining(
        child: Center(child: CircularProgressIndicator.adaptive()),
      );
    }
    if (state.units.isEmpty) {
      final foreground = isDark ? Colors.white : const Color(0xFF0C312B);
      // Web parity: styled empty-state card (orange icon box + heading + copy)
      // under the "ASSET CUSTOMIZATION STATUS" header, not bare text.
      return SliverToBoxAdapter(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 20),
              child: Row(
                children: [
                  const Icon(
                    LucideIcons.paintBucket,
                    size: 16,
                    color: _kPortfolioOrange,
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'ASSET CUSTOMIZATION STATUS',
                        style: GoogleFonts.gelasio(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 2,
                          color: foreground.withOpacity(0.6),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withOpacity(0.02)
                    : const Color(0xFFF4EFE3),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: foreground.withOpacity(0.06)),
                boxShadow: isDark
                    ? null
                    : [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.03),
                          blurRadius: 20,
                          offset: const Offset(0, 10),
                        ),
                      ],
              ),
              child: Column(
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: _kPortfolioOrange.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: const Icon(
                      LucideIcons.layoutGrid,
                      color: _kPortfolioOrange,
                      size: 30,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'NO UNITS FOUND',
                    style: GoogleFonts.inter(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: foreground,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Custom Views opens once a unit is allotted to you.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      height: 1.6,
                      color: foreground.withOpacity(0.5),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return SliverList(
      delegate: SliverChildBuilderDelegate((context, index) {
        // Web parity: "Select Unit to Customize" header above the cards.
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 20),
            child: Row(
              children: [
                const Icon(
                  LucideIcons.paintBucket,
                  size: 16,
                  color: _kPortfolioOrange,
                ),
                const SizedBox(width: 12),
                Text(
                  'ASSET CUSTOMIZATION STATUS',
                  style: GoogleFonts.gelasio(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2,
                    color: Theme.of(
                      context,
                    ).colorScheme.onSurface.withOpacity(0.6),
                  ),
                ),
              ],
            ),
          );
        }
        return _UnitCard(
          unit: state.units[index - 1],
          isDark: isDark,
          onViewHistory: () {
            if (mounted) setState(() => _activeTab = 1);
          },
        );
      }, childCount: state.units.length + 1),
    );
  }

  Widget _buildHistoryList(MyCustomViewsState state, bool isDark) {
    if (state.isLoadingHistory) {
      return const SliverFillRemaining(
        child: Center(child: CircularProgressIndicator.adaptive()),
      );
    }

    final foreground = isDark ? Colors.white : const Color(0xFF0C312B);
    final q = _historyQuery.trim().toLowerCase();
    // Web parity: filter by project title or log id.
    final filtered = state.history.where((req) {
      if (q.isEmpty) return true;
      final title = (req['project']?['title'] ?? '').toString().toLowerCase();
      final id = (req['_id'] ?? '').toString().toLowerCase();
      return title.contains(q) || id.contains(q);
    }).toList();

    return SliverList(
      delegate: SliverChildBuilderDelegate((context, index) {
        if (index == 0) {
          return _buildHistoryHeader(filtered.length, foreground, isDark);
        }
        if (filtered.isEmpty) {
          // Web parity: dashed "No history found" box.
          return Container(
            padding: const EdgeInsets.symmetric(vertical: 60),
            decoration: BoxDecoration(
              color: foreground.withOpacity(0.02),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: foreground.withOpacity(0.12),
                style: BorderStyle.solid,
              ),
            ),
            child: Center(
              child: Text(
                'NO HISTORY FOUND',
                style: GoogleFonts.gelasio(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2,
                  color: foreground.withOpacity(0.68),
                ),
              ),
            ),
          );
        }
        final req = filtered[index - 1];
        return _HistoryCard(
          req: req,
          isDark: isDark,
          onTap: () => _DetailDialog.show(context, ref, req, state.units),
        );
      }, childCount: filtered.isEmpty ? 2 : filtered.length + 1),
    );
  }

  // Web parity: "SELECTION HISTORY" header + LOGS count + search bar.
  Widget _buildHistoryHeader(int count, Color fg, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(LucideIcons.clock, size: 16, color: fg),
                const SizedBox(width: 12),
                Text(
                  'SELECTION HISTORY',
                  style: GoogleFonts.gelasio(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2,
                    color: fg.withOpacity(0.6),
                  ),
                ),
              ],
            ),
            Text(
              '$count LOGS',
              style: GoogleFonts.gelasio(
                fontSize: 8,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.5,
                color: fg.withOpacity(0.68),
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Container(
          height: 52,
          decoration: BoxDecoration(
            color: isDark
                ? Colors.white.withOpacity(0.03)
                : const Color(0xFFF4EFE3),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: fg.withOpacity(0.08)),
          ),
          child: TextField(
            onChanged: (v) => setState(() => _historyQuery = v),
            style: GoogleFonts.gelasio(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
              color: fg,
            ),
            decoration: InputDecoration(
              isCollapsed: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 18),
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              prefixIcon: Icon(
                LucideIcons.search,
                size: 16,
                color: fg.withOpacity(0.4),
              ),
              hintText: 'Search Records',
              hintStyle: GoogleFonts.gelasio(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.5,
                color: fg.withOpacity(0.68),
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _UnitCard extends ConsumerWidget {
  final dynamic unit;
  final bool isDark;

  /// Opens the HISTORY tab.
  final VoidCallback onViewHistory;
  const _UnitCard({
    required this.unit,
    required this.isDark,
    required this.onViewHistory,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = unit['customizationStatus'] ?? 'NOT_STARTED';
    final foreground = isDark ? Colors.white : const Color(0xFF0C312B);

    return Container(
      margin: const EdgeInsets.only(bottom: 24),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF141B3A) : const Color(0xFFF4EFE3),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark
              ? Colors.white.withOpacity(0.1)
              : Colors.black.withOpacity(0.05),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.all(24),
            child: Row(
              children: [
                _IconBox(icon: LucideIcons.building2, isDark: isDark),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        unit['bookingId']
                                ?.toString()
                                .substring(
                                  unit['bookingId'].toString().length - 8,
                                )
                                .toUpperCase() ??
                            'UNIT',
                        style: GoogleFonts.inter(
                          fontSize: 7,
                          fontWeight: FontWeight.w600,
                          color: foreground.withOpacity(0.68),
                          letterSpacing: 1,
                        ),
                      ),
                      Text(
                        unit['projectName']?.toString().toUpperCase() ??
                            'M4 PROPERTY',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: foreground,
                        ),
                      ),
                    ],
                  ),
                ),
                _StatusBadge(status: status, isDark: isDark),
              ],
            ),
          ),

          Divider(
            height: 1,
            color: isDark
                ? Colors.white.withOpacity(0.05)
                : Colors.black.withOpacity(0.05),
          ),

          // Details Grid
          Padding(
            padding: const EdgeInsets.all(24),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Web parity: Project / Unit No. / Config (status is in the badge).
                _DetailItem(
                  label: 'PROPERTY',
                  value: unit['projectName']?.toString() ?? 'N/A',
                  isDark: isDark,
                ),
                _DetailItem(
                  label: 'UNIT NO.',
                  value: unit['unitNumber']?.toString() ?? 'N/A',
                  isDark: isDark,
                ),
                _DetailItem(
                  label: 'CONFIG',
                  value: unit['config']?.toString() ?? 'N/A',
                  isDark: isDark,
                  isPrimary: true,
                ),
              ],
            ),
          ),

          // Action Button
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: InkWell(
              onTap: () async {
                // The website's rule: with every allowed change used, ask the
                // server (want-change); then the admin's days window.
                final key = allottedUnitId(unit as Map) ?? '';
                if (!_checking.add(key)) return;
                final limits = currentCustomViewsLimits(ref);
                final api = ref.read(apiClientProvider);
                // The flat's saved choices, read fresh alongside the check so
                // the wizard opens with them ticked (web parity).
                final savedChoices = _savedChoicesFor(api, unit);
                final AllottedUnitCheck check;
                final Map<String, dynamic>? saved;
                try {
                  check = await checkAllottedUnit(api, unit, limits);
                  saved = await savedChoices;
                } finally {
                  _checking.remove(key);
                }
                if (!context.mounted) return;
                if (check.lock != null) {
                  showFlatLockedDialog(
                    context,
                    unit: unit,
                    lock: check.lock!,
                    limits: limits,
                    message: check.message,
                    onViewHistory: onViewHistory,
                  );
                  return;
                }

                // Sets the unit's own property, number and type, which the
                // wizard then locks, and opens on CHOOSE MATERIALS.
                openAllottedUnit(ref, unit);
                // What was already saved for this flat comes back ticked.
                if (saved != null) {
                  ref.read(customViewsSelectionsProvider.notifier).state =
                      saved;
                }

                if (context.canPop()) {
                  // Reached as a pushed route (from MY PROPERTIES): push the
                  // wizard too. Switching a shell tab from here would change
                  // the screen underneath this route and leave it on top.
                  context.push('/custom-views');
                } else {
                  ref.read(previousNavigationProvider.notifier).state = 7;
                  ref.read(navigationProvider.notifier).state = 6;
                }
              },
              borderRadius: BorderRadius.circular(20),
              child: Container(
                height: 58,
                decoration: BoxDecoration(
                  color: foreground,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Center(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        status == 'NOT_STARTED'
                            ? 'START PERSONALISATION'
                            : 'MANAGE SELECTION',
                        style: GoogleFonts.inter(
                          color: isDark
                              ? const Color(0xFF0C312B)
                              : const Color(0xFFF4EFE3),
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Icon(
                        LucideIcons.chevronRight,
                        size: 16,
                        color: isDark
                            ? const Color(0xFF0C312B)
                            : const Color(0xFFF4EFE3),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ).animate().fadeIn(duration: 600.ms).slideY(begin: 0.1, end: 0);
  }
}

class _HistoryCard extends StatelessWidget {
  final dynamic req;
  final bool isDark;
  final VoidCallback onTap;
  const _HistoryCard({
    required this.req,
    required this.isDark,
    required this.onTap,
  });

  String _fmtDate(dynamic raw) {
    if (raw == null) return 'N/A';
    try {
      final d = DateTime.parse(raw.toString()).toLocal();
      // Day first, month in letters (15 DEC 2026): the website's
      // month/day/year read as a wrong date in India.
      return DateFormat('dd MMM yyyy').format(d).toUpperCase();
    } catch (_) {
      return 'N/A';
    }
  }

  @override
  Widget build(BuildContext context) {
    final foreground = isDark ? Colors.white : const Color(0xFF0C312B);
    final id =
        req['_id']
            ?.toString()
            .substring(req['_id'].toString().length - 6)
            .toUpperCase() ??
        'UNK';
    final status = req['status'] ?? 'Submitted';
    final space = req['space']?.toString().toUpperCase() ?? 'N/A';
    final date = _fmtDate(req['createdAt']);

    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: isDark
              ? const Color(0xFF141B3A).withOpacity(0.4)
              : Colors.white,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
            color: isDark
                ? Colors.white.withOpacity(0.1)
                : Colors.black.withOpacity(0.05),
          ),
          boxShadow: isDark
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.04),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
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
                      // Web parity: #ID badge first, then status badge.
                      Row(
                        children: [
                          _StatusBadge(
                            status: '#$id',
                            isDark: isDark,
                            customColor: Colors.grey,
                          ),
                          const SizedBox(width: 8),
                          _StatusBadge(status: status, isDark: isDark),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        req['project']?['title']?.toString().toUpperCase() ??
                            'STANDARD UNIT',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: foreground,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withOpacity(0.05)
                        : Colors.black.withOpacity(0.03),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: foreground.withOpacity(0.06)),
                  ),
                  child: Icon(
                    LucideIcons.chevronRight,
                    size: 18,
                    color: foreground.withOpacity(0.4),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Divider(height: 1, color: foreground.withOpacity(0.08)),
            const SizedBox(height: 16),
            // Web parity: CONFIGURATION (left) / LOGGED ON (right).
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _HistoryMeta(
                    label: 'CONFIGURATION',
                    value: space,
                    foreground: foreground,
                    alignEnd: false,
                  ),
                ),
                _HistoryMeta(
                  label: 'LOGGED ON',
                  value: date,
                  foreground: foreground,
                  alignEnd: true,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryMeta extends StatelessWidget {
  final String label;
  final String value;
  final Color foreground;
  final bool alignEnd;
  const _HistoryMeta({
    required this.label,
    required this.value,
    required this.foreground,
    required this.alignEnd,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: alignEnd
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.gelasio(
            fontSize: 8,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.5,
            color: foreground.withOpacity(0.68),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          value,
          textAlign: alignEnd ? TextAlign.right : TextAlign.left,
          style: GoogleFonts.inter(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: foreground,
          ),
        ),
      ],
    );
  }
}

class _DetailDialog {
  static void show(
    BuildContext context,
    WidgetRef ref,
    dynamic req,
    List<dynamic> units,
  ) {
    showM4Dialog(
      context: context,
      builder: (context) {
        String? errorMessage;

        return StatefulBuilder(
          builder: (context, setState) {
            return Dialog(
              backgroundColor: Theme.of(context).colorScheme.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              child: Container(
                // Medium-size, internally scrollable modal.
                constraints: BoxConstraints(
                  maxWidth: 400,
                  maxHeight: MediaQuery.of(context).size.height * 0.72,
                ),
                child: Stack(
                  children: [
                    SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(24, 52, 24, 0),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                _StatusBadge(
                                  status:
                                      'LOG ID: ${req['_id'].toString().substring(req['_id'].toString().length - 8).toUpperCase()}',
                                  isDark:
                                      Theme.of(context).brightness ==
                                      Brightness.dark,
                                  customColor: Colors.grey,
                                ),
                                _StatusBadge(
                                  status:
                                      req['status']?.toString().toUpperCase() ??
                                      'PENDING',
                                  isDark:
                                      Theme.of(context).brightness ==
                                      Brightness.dark,
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  req['project']?['title'] ??
                                      'Standard Selection',
                                  style: GoogleFonts.gelasio(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.5,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: Icon(
                                        LucideIcons.mapPin,
                                        size: 12,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.primary.withOpacity(0.6),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    // Web parity: wraps to a second line (no overflow).
                                    Expanded(
                                      child: Text(
                                        req['space']
                                                ?.toString()
                                                .toUpperCase() ??
                                            'FULL UNIT',
                                        style: GoogleFonts.inter(
                                          fontSize: 9,
                                          fontWeight: FontWeight.w500,
                                          letterSpacing: 1.2,
                                          height: 1.4,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurface
                                              .withOpacity(0.68),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(24, 32, 24, 0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const _SectionTitle(
                                  title: 'CHOSEN SPECIFICATIONS',
                                ),
                                const SizedBox(height: 16),
                                // Web parity: skip space/spaces/status; show
                                // "Room → Category" + material (ids resolved).
                                ...(() {
                                  final scheme = Theme.of(context).colorScheme;
                                  final selections =
                                      req['selections'] as Map? ?? {};
                                  Widget specCard(String label, String name) {
                                    return Container(
                                      margin: const EdgeInsets.only(bottom: 12),
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: scheme.onSurface.withOpacity(
                                          0.03,
                                        ),
                                        borderRadius: BorderRadius.circular(20),
                                        border: Border.all(
                                          color: scheme.onSurface.withOpacity(
                                            0.05,
                                          ),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 44,
                                            height: 44,
                                            decoration: BoxDecoration(
                                              color: scheme.onSurface
                                                  .withOpacity(0.06),
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                            ),
                                            child: Icon(
                                              LucideIcons.box,
                                              size: 20,
                                              color: scheme.onSurface
                                                  .withOpacity(0.6),
                                            ),
                                          ),
                                          const SizedBox(width: 16),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  label.toUpperCase(),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: GoogleFonts.inter(
                                                    fontSize: 7,
                                                    fontWeight: FontWeight.w600,
                                                    letterSpacing: 1.0,
                                                    color: scheme.onSurface
                                                        .withOpacity(0.68),
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  name.toUpperCase(),
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: GoogleFonts.inter(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    letterSpacing: 0.5,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }

                                  // Resolve category ids -> names and render
                                  // "Room → Category : Material", grouped by room.
                                  final categoryNames = ref
                                      .read(myCustomViewsProvider)
                                      .categoryNames;
                                  final rows = <Widget>[];
                                  for (final r in buildSelectionRows(
                                    selections,
                                    categoryNames,
                                  )) {
                                    rows.add(
                                      specCard(r.label, r.materialWithCode),
                                    );
                                  }
                                  return rows;
                                })(),
                              ],
                            ),
                          ),
                          const SizedBox(height: 32),
                          if (errorMessage != null)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                                vertical: 8,
                              ),
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.red.withOpacity(0.1),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: Colors.red.withOpacity(0.2),
                                  ),
                                ),
                                child: Text(
                                  errorMessage!.toUpperCase(),
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.inter(
                                    color: Colors.redAccent,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w500,
                                    letterSpacing: 1.0,
                                  ),
                                ),
                              ),
                            ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
                            child: Row(
                              children: [
                                if (!([
                                  'Approved',
                                  'Completed',
                                  'Rejected',
                                  'Closed',
                                ].contains(req['status'])))
                                  Expanded(
                                    child: GestureDetector(
                                      onTap: () async {
                                        // The website's rule, with the
                                        // server deciding: when no change is
                                        // left or the days have passed, ask
                                        // the server (want-change) and go on
                                        // only if it says yes.
                                        final limits = currentCustomViewsLimits(
                                          ref,
                                        );
                                        final record = req as Map;
                                        final recordId = (record['_id'] ?? '')
                                            .toString();
                                        // The flat this record is for: its
                                        // windowExpired when the record has
                                        // none.
                                        final bookingRef = record['bookingId'];
                                        final bookingKey = (bookingRef is Map)
                                            ? bookingRef['_id']
                                            : bookingRef;
                                        Map? flat;
                                        for (final u in units) {
                                          if (u is Map &&
                                              bookingKey != null &&
                                              u['bookingId'] == bookingKey) {
                                            flat = u;
                                            break;
                                          }
                                        }
                                        if (!_checking.add(recordId)) return;
                                        final AllottedUnitCheck check;
                                        try {
                                          check = await checkCustomViewsChange(
                                            ref.read(apiClientProvider),
                                            record,
                                            limits,
                                            customizationId: recordId,
                                            windowExpired:
                                                record['windowExpired'] ??
                                                flat?['windowExpired'],
                                          );
                                        } finally {
                                          _checking.remove(recordId);
                                        }
                                        if (!context.mounted) return;
                                        if (check.lock != null) {
                                          setState(() {
                                            errorMessage =
                                                check.message ??
                                                windowExpiredMessage(limits);
                                          });
                                          return;
                                        }

                                        final booking = req['bookingId'];
                                        final bId = (booking is Map)
                                            ? booking['_id']
                                            : booking;
                                        final unitNo = (booking is Map)
                                            ? booking['unitNumber']
                                            : null;
                                        final config = req['unitType'];
                                        // `project` arrives populated or as
                                        // the bare id.
                                        final project = customViewsProjectIdOf(
                                          req['project'],
                                        );

                                        ref
                                                .read(
                                                  customViewsBookingIdProvider
                                                      .notifier,
                                                )
                                                .state =
                                            bId;
                                        // Allocation-based records send
                                        // allocationId instead; set it
                                        // explicitly (null when absent) so a
                                        // previous selection never leaks in.
                                        ref
                                            .read(
                                              customViewsAllocationIdProvider
                                                  .notifier,
                                            )
                                            .state = customViewsRecordId(
                                          req['allocationId'],
                                        );
                                        // Clears another project's rooms;
                                        // this request's own values follow.
                                        selectCustomViewsProject(ref, project);
                                        ref
                                                .read(
                                                  customViewsActiveSpaceProvider
                                                      .notifier,
                                                )
                                                .state =
                                            null;
                                        ref
                                            .read(
                                              customViewsBlockProvider.notifier,
                                            )
                                            .state = req['block']
                                            ?.toString();
                                        ref
                                            .read(
                                              customViewsWingProvider.notifier,
                                            )
                                            .state = req['wing']
                                            ?.toString();
                                        ref
                                            .read(
                                              customViewsUnitNumberProvider
                                                  .notifier,
                                            )
                                            .state = unitNo
                                            ?.toString();
                                        ref
                                                .read(
                                                  customViewsUnitProvider
                                                      .notifier,
                                                )
                                                .state =
                                            config ?? '3 BHK';
                                        ref
                                                .read(
                                                  customViewsEditModeProvider
                                                      .notifier,
                                                )
                                                .state =
                                            true;
                                        ref
                                            .read(
                                              customViewsSelectionsProvider
                                                  .notifier,
                                            )
                                            .state = Map<String, dynamic>.from(
                                          req['selections'] as Map? ?? {},
                                        );

                                        ref
                                                .read(
                                                  customViewsStepProvider
                                                      .notifier,
                                                )
                                                .state =
                                            0;
                                        ref
                                                .read(
                                                  previousNavigationProvider
                                                      .notifier,
                                                )
                                                .state =
                                            7;
                                        ref
                                                .read(
                                                  navigationProvider.notifier,
                                                )
                                                .state =
                                            6;

                                        Navigator.pop(context);
                                      },
                                      child: Container(
                                        height: 54,
                                        decoration: BoxDecoration(
                                          color: Colors.black,
                                          borderRadius: BorderRadius.circular(
                                            20,
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 18,
                                        ),
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            'MODIFY SELECTIONS',
                                            textAlign: TextAlign.center,
                                            style: GoogleFonts.inter(
                                              color: Colors.white,
                                              fontSize: 10,
                                              fontWeight: FontWeight.w600,
                                              letterSpacing: 1,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                if (!([
                                  'Approved',
                                  'Completed',
                                  'Rejected',
                                  'Closed',
                                ].contains(req['status'])))
                                  const SizedBox(width: 12),
                                Expanded(
                                  child: GestureDetector(
                                    onTap: () => Navigator.pop(context),
                                    child: Container(
                                      height: 54,
                                      decoration: BoxDecoration(
                                        color: Colors.transparent,
                                        borderRadius: BorderRadius.circular(20),
                                        border: Border.all(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurface
                                              .withOpacity(0.1),
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 18,
                                      ),
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          'CLOSE VIEW',
                                          textAlign: TextAlign.center,
                                          style: GoogleFonts.inter(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onSurface
                                                .withOpacity(0.68),
                                            fontSize: 9,
                                            fontWeight: FontWeight.w500,
                                            letterSpacing: 1,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Web parity: close (X) button in the top-right corner.
                    Positioned(
                      top: 12,
                      right: 12,
                      child: GestureDetector(
                        onTap: () => Navigator.pop(context),
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurface.withOpacity(0.06),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            LucideIcons.x,
                            size: 16,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurface.withOpacity(0.6),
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
}

// Helpers
class _SectionTitle extends StatelessWidget {
  final String title;
  const _SectionTitle({required this.title});

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: GoogleFonts.gelasio(
        fontSize: 8,
        fontWeight: FontWeight.w700,
        letterSpacing: 2,
        color: Theme.of(context).colorScheme.onSurface.withOpacity(0.68),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String status;
  final bool isDark;
  final Color? customColor;
  const _StatusBadge({
    required this.status,
    required this.isDark,
    this.customColor,
  });

  @override
  Widget build(BuildContext context) {
    final Color color = customColor ?? _getStatusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withOpacity(0.2)),
      ),
      child: Text(
        // Web parity: "NOT STARTED" (space, not underscore).
        status.replaceAll('_', ' ').toUpperCase(),
        style: GoogleFonts.inter(
          color: color,
          fontSize: 8,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  // Web parity: getStatusStyles() — requested/pending/submitted = amber,
  // approved/closed = green, completed/reviewed/contacted = blue,
  // rejected = red, everything else (draft, not_started) = grey.
  Color _getStatusColor(String status) {
    switch (status.toLowerCase()) {
      case 'approved':
      case 'closed':
        return const Color(0xFF163A2C); // green-500
      case 'completed':
      case 'reviewed':
      case 'contacted':
        return const Color(0xFFC5A35B); // blue-500
      case 'rejected':
        return const Color(0xFFC65B46); // red-500
      case 'requested':
      case 'pending':
      case 'submitted':
        return const Color(0xFFC5A35B); // amber-500
      default:
        return Colors.grey;
    }
  }
}

class _IconBox extends StatelessWidget {
  final IconData icon;
  final bool isDark;
  final Color? color;
  const _IconBox({required this.icon, required this.isDark, this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color:
            color?.withOpacity(0.1) ??
            (isDark
                ? Colors.white.withOpacity(0.05)
                : Colors.black.withOpacity(0.03)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(
        icon,
        size: 20,
        color: color ?? (isDark ? Colors.white : const Color(0xFF0C312B)),
      ),
    );
  }
}

class _DetailItem extends StatelessWidget {
  final String label;
  final String value;
  final bool isDark;
  final bool isPrimary;
  const _DetailItem({
    required this.label,
    required this.value,
    required this.isDark,
    this.isPrimary = false,
  });

  @override
  Widget build(BuildContext context) {
    final foreground = isDark ? Colors.white : const Color(0xFF0C312B);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 8,
            fontWeight: FontWeight.w600,
            color: foreground.withOpacity(0.68),
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          value.toUpperCase(),
          style: GoogleFonts.inter(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: isPrimary
                ? Theme.of(context).colorScheme.primary
                : foreground,
          ),
        ),
      ],
    );
  }
}
