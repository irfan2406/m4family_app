import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'dart:ui';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:m4_mobile/presentation/widgets/conditional_drawer.dart';
import 'package:m4_mobile/presentation/widgets/cp_bottom_nav.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/cp_shell_provider.dart';
import 'package:m4_mobile/presentation/providers/custom_views_provider.dart';
import 'package:m4_mobile/presentation/widgets/custom_views_enquiry.dart';
import 'package:m4_mobile/presentation/widgets/custom_views_showcase.dart';
import 'package:go_router/go_router.dart';

class GuestCustomViewsScreen extends ConsumerStatefulWidget {
  const GuestCustomViewsScreen({super.key});

  @override
  ConsumerState<GuestCustomViewsScreen> createState() =>
      _GuestCustomViewsScreenState();
}

class _GuestCustomViewsScreenState
    extends ConsumerState<GuestCustomViewsScreen> {
  final ScrollController _scrollController = ScrollController();

  // Backend-driven: the "Interactive Living" tiles come from the admin's
  // SHOWCASE content (Central Content Hub). Admin add / edit / remove reflects
  // here on the next open — no hardcoded categories.
  List<Map<String, String>> _categories = [];

  @override
  void initState() {
    super.initState();
    _fetchShowcase();
    // Admin Panel page copy is re-read on every open (backend request), so a
    // copy fetched earlier this session is not reused. Checked before the
    // first build loads it, so a first open fetches once.
    if (ref.exists(customizationPageProvider)) {
      Future.microtask(() {
        if (mounted) ref.invalidate(customizationPageProvider);
      });
    }
  }

  /// Pull-to-refresh: the page copy and the showcase tiles, fresh.
  Future<void> _refresh() async {
    ref.invalidate(customizationPageProvider);
    await Future.wait([
      ref.read(customizationPageProvider.future),
      _fetchShowcase(),
    ]);
  }

  Future<void> _fetchShowcase() async {
    try {
      final api = ref.read(apiClientProvider);
      final role = (ref.read(authProvider).user?['role'] ?? 'guest')
          .toString()
          .toLowerCase();
      final res = await api.getContent(
        'showcase',
        role: role.isEmpty ? 'guest' : role,
      );
      // Every post with a picture, titled or not (the title is optional in
      // the admin and never drawn); one without a picture is skipped.
      final items = parseShowcaseItems(res.data, api.resolveUrl);
      if (mounted) setState(() => _categories = items);
    } catch (_) {
      // Leave the grid empty on failure rather than showing stale/stock tiles.
    }
  }

  /// The page button (customization_cta_text). Website rule: the link
  /// "/custom-views" (or none) opens the enquiry form; any other link opens.
  Widget _ctaButton(CustomizationPageContent page) => CustomViewsCtaButton(
    text: page.ctaText,
    onTap: () => openCustomViewsCta(context, page.ctaLink),
  );

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final role = (ref.watch(authProvider).user?['role'] ?? '')
        .toString()
        .toLowerCase();
    final isCp = role == 'cp';
    // Admin Panel > Custom Views title and text (GET /api/config); the
    // built-in copy stands in until it loads or when it is unset.
    final page =
        ref.watch(customizationPageProvider).valueOrNull ??
        CustomizationPageContent.empty;

    return Scaffold(
      backgroundColor: isDark ? Colors.black : const Color(0xFFF4EFE3),
      drawer: const ConditionalDrawer(),
      extendBody: true,
      bottomNavigationBar: isCp
          ? CpBottomNav(
              currentIndex: -1,
              onTap: (i) {
                ref.read(cpNavigationIndexProvider.notifier).state = i;
                if (context.canPop()) context.pop();
              },
            )
          : null,
      body: RefreshIndicator(
        // Pull down to re-read the Admin Panel's Custom Views copy and tiles.
        onRefresh: _refresh,
        child: CustomScrollView(
          controller: _scrollController,
          // Pull-to-refresh works on short pages too.
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            // 🔝 Premium Header
            SliverAppBar(
              pinned: true,
              backgroundColor: isDark
                  ? const Color(0xFF0B1026)
                  : const Color(0xFFF4EFE3),
              elevation: 0,
              leadingWidth: 72,
              toolbarHeight: 80,
              flexibleSpace: ClipRRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                  child: Container(color: Colors.transparent),
                ),
              ),
              leading: Center(
                child: _HeaderCircleAction(
                  icon: LucideIcons.arrowLeft,
                  // Pop back to wherever we came from (CP/user/guest all push this
                  // screen); fall back to home only if there's nothing to pop.
                  onTap: () =>
                      context.canPop() ? context.pop() : context.go('/home'),
                ),
              ),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'CUSTOM VIEWS',
                    style: GoogleFonts.inter(
                      color: isDark ? Colors.white : const Color(0xFF155A4F),
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      letterSpacing: 0.5,
                    ),
                  ),
                ],
              ),
            ),

            // 🎭 Hero Section: the Admin Panel title and text, hidden when
            // customization_is_visible is off. The page button stays then
            // (website parity), 40 under the header; without it the pictures
            // start 40 under the header.
            if (!page.isVisible)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  25,
                  40,
                  25,
                  page.ctaText.isEmpty ? 0 : 32,
                ),
                sliver: SliverToBoxAdapter(
                  child: page.ctaText.isEmpty
                      ? const SizedBox.shrink()
                      : Center(child: _ctaButton(page)),
                ),
              )
            else
            SliverPadding(
              // 32 under the text, the same as between the title and its
              // line, so the pictures follow on (it was 60 + 40 = 100).
              padding: const EdgeInsets.fromLTRB(25, 40, 25, 32),
              sliver: SliverToBoxAdapter(
                child: Column(
                  children: [
                    Text(
                          page.title.isNotEmpty
                              ? page.title.toUpperCase()
                              : 'DESIGN\nYOUR\nDESTINY',
                          textAlign: TextAlign.center,
                          // Web parity: font-light serif (elegant, thin
                          // high-contrast), not a heavy slab display face.
                          style: GoogleFonts.gelasio(
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF0C312B),
                            // An admin title is a sentence, not three words,
                            // so it is set smaller.
                            fontSize: page.title.isNotEmpty ? 34 : 52,
                            fontWeight: FontWeight.w400,
                            height: 1.1,
                            letterSpacing: -1,
                          ),
                        )
                        .animate()
                        .fadeIn(duration: 800.ms)
                        .slideY(begin: 0.2, end: 0),
                    const SizedBox(height: 32),
                    Container(
                      width: 50,
                      height: 1.5,
                      color: (isDark ? Colors.white : const Color(0xFF0C312B))
                          .withOpacity(0.2),
                    ),
                    const SizedBox(height: 48),
                    Text(
                      page.description.isNotEmpty
                          ? page.description
                          : 'Experience the future of home personalisation. Our proprietary Custom Views suite allows you to visualise and craft your dream space before it\'s even built. Every M4 residence is a bespoke masterpiece, where your vision dictates the architecture of luxury. Beyond standard configurations, we offer a multi-sensory design experience—from haptic material selection to precision spatial planning. Our suite ensures that your digital blueprint translates into a tangible sanctuary of unparalleled refinement.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.inter(
                        color: (isDark ? Colors.white : const Color(0xFF0C312B))
                            .withOpacity(0.7),
                        fontSize: 14,
                        height: 1.8,
                        fontWeight: FontWeight.w500,
                      ),
                    ).animate().fadeIn(delay: 400.ms, duration: 800.ms),
                    // The Admin Panel button (customization_cta_text), 32
                    // under the text as on the website. None when unset.
                    if (page.ctaText.isNotEmpty) ...[
                      const SizedBox(height: 32),
                      _ctaButton(page),
                    ],
                  ],
                ),
              ),
            ),

            // 🖼️ The admin's Showcase pictures: one per row, full width, in
            // the 16:9 shape of a video. Each is the uploaded picture as it is
            // — filling the frame, with no shading and no text over it.
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 25),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final cat = _categories[index];
                  final image = cat['image']!;
                  return Padding(
                        padding: EdgeInsets.only(
                          bottom: index == _categories.length - 1 ? 0 : 25,
                        ),
                        // The shared Showcase picture (custom_views_showcase
                        // .dart): the title is only read out, never drawn.
                        child: ShowcasePicture(
                          image: image,
                          title: cat['title']!,
                        ),
                      )
                      .animate()
                      .fadeIn(delay: (150 * index).ms)
                      .scale(begin: const Offset(0.9, 0.9));
                }, childCount: _categories.length),
              ),
            ),

            // Final Space
            const SliverToBoxAdapter(child: SizedBox(height: 100)),
          ],
        ),
      ),
    );
  }
}

class _HeaderCircleAction extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _HeaderCircleAction({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withOpacity(0.1)
              : const Color(0xFFF4EFE3),
          shape: BoxShape.circle,
          border: Border.all(
            color: (isDark ? Colors.white : const Color(0xFF0C312B))
                .withOpacity(0.05),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.05),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Icon(
          icon,
          color: isDark ? Colors.white : const Color(0xFF0C312B),
          size: 18,
        ),
      ),
    );
  }
}
