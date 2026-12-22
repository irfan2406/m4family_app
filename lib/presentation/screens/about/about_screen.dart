import 'dart:ui';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/core/utils/media_url.dart';
import 'package:m4_mobile/core/utils/image_variants.dart';
import 'package:m4_mobile/presentation/widgets/blur_placeholder.dart';
import 'package:m4_mobile/presentation/widgets/article_text.dart';
import 'package:m4_mobile/core/utils/validators.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/presentation/widgets/side_menu_button.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/widgets/conditional_drawer.dart';
import 'package:m4_mobile/presentation/widgets/main_shell.dart';
import 'package:m4_mobile/presentation/widgets/portal_bottom_nav.dart';
import 'package:m4_mobile/presentation/widgets/nav_auto_hide.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/widgets/guest_main_shell.dart';
import 'package:m4_mobile/presentation/widgets/ios/ios_dialogs.dart';
import 'package:go_router/go_router.dart';
import 'package:m4_mobile/presentation/widgets/shell_back.dart';

/// A toast that sits ABOVE an open dialog.
///
/// [ScaffoldMessenger] hands its SnackBar to the nearest [Scaffold], which for
/// a dialog route is the page underneath — so a message raised from inside the
/// custom-views enquiry popup was drawn behind it. The root [Overlay] is above
/// every route, dialogs included.
void _showTopToast(
  BuildContext context,
  String message, {
  bool success = false,
}) {
  final overlay = Overlay.of(context, rootOverlay: true);
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) => Positioned(
      top: MediaQuery.of(ctx).padding.top + 16,
      left: 20,
      right: 20,
      child: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: BoxDecoration(
            color: success ? const Color(0xFF163A2C) : const Color(0xFFC65B46),
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.22),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Text(
            message,
            style: GoogleFonts.inter(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              height: 1.4,
            ),
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  Future.delayed(const Duration(seconds: 3), () {
    if (entry.mounted) entry.remove();
  });
}

/// Brand green for every icon on this page in light mode (Figma #155A4F, the
/// active step fill). The theme's light `primary` is a near-black green, which
/// made the step and section icons read as black.
const Color _kIconGreen = Color(0xFF155A4F);

/// The step icons (About … Custom Views): 24px, dark green and bold, so the
/// admin's fine line art reads clearly (at 16px it looked faint and grey).
/// Its alpha is raised as the amenity icons' is, and the drawing is painted
/// again [_kStepIconStroke] points to each side, which thickens every line
/// evenly without changing the icon's shape.
const double _kStepIconSize = 24;
const double _kStepIconStroke = 0.35;
const double _kStepIconAlphaGain = 1.25;

/// Body copy here never folds behind a "Read more".
const int _kNeverCollapse = 1 << 30;

/// The 4 Pillars cards' side paddings tried, largest (the usual) first; the
/// first at which every card's lines end together is used (_pillarLayout).
const List<double> _kPillarSidePaddings = [20, 16, 14, 12, 10];

/// The Admin Panel's Who We Are step icons: `aboutTabIcons` in the public
/// config — `{about, journey, pillars, philosophy, custom}`, each an uploaded
/// picture path or an icon name (web parity). Re-read on every open of the
/// page; the last answer stays on screen while it reloads, so the default
/// icons never flash back in between.
final _aboutTabIconsProvider = FutureProvider<Map<String, dynamic>>((
  ref,
) async {
  final res = await ref.read(apiClientProvider).getPublicConfig();
  final data = res.data is Map ? res.data['data'] : null;
  // Not a config reply: an error keeps the icons already shown.
  if (data is! Map) throw StateError('config unavailable');
  final icons = data['aboutTabIcons'];
  return icons is Map ? Map<String, dynamic>.from(icons) : const {};
});

class AboutScreen extends ConsumerStatefulWidget {
  /// True when this is a tab inside a portal shell (guest, customer, CP or
  /// investor), which already owns the menu. A nested drawer of our own would
  /// open underneath the shell's floating nav pill instead of over it.
  final bool embedded;

  /// The tab index provider of the shell this tab lives in. Null means the
  /// guest shell (its original home). Its back button returns to that shell's
  /// Home, and opening the tab re-reads the content.
  final StateProvider<int>? shellIndexProvider;

  /// This screen's own tab index within that shell.
  final int shellTabIndex;

  const AboutScreen({
    super.key,
    this.embedded = false,
    this.shellIndexProvider,
    this.shellTabIndex = 2,
  });

  @override
  ConsumerState<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends ConsumerState<AboutScreen> {
  int _currentStep = 0;
  Map<String, dynamic>? _cmsData;
  bool _isLoading = true;

  /// The last 4 Pillars card layout and what it was worked out for.
  Object? _pillarLayoutKey;
  ({double sidePad, double height}) _pillarLayoutValue = (
    sidePad: 20,
    height: 0,
  );
  String? _error;

  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _scrollController = ScrollController();
  bool _isSubmitting = false;

  @override
  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_fontsChanged);
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  static const List<Map<String, dynamic>> _steps = [
    {'id': 'about', 'label': 'About', 'icon': LucideIcons.users},
    {'id': 'journey', 'label': 'Journey', 'icon': LucideIcons.milestone},
    {'id': 'pillars', 'label': '4 Pillars', 'icon': LucideIcons.shieldCheck},
    {'id': 'philosophy', 'label': 'Philosophy', 'icon': LucideIcons.eye},
    {'id': 'custom', 'label': 'Custom Views', 'icon': LucideIcons.compass},
  ];

  static const List<Map<String, String>> _milestones = [
    {
      'year': "2011",
      'title': "Foundations",
      'desc':
          "M4 Family established its roots in Mumbai's premium real estate landscape with a vision for excellence.",
    },
    {
      'year': "2015",
      'title': "Aura Heights",
      'desc':
          "A landmark delivery at Grant Road, setting new standards for refined urban living.",
    },
    {
      'year': "2019",
      'title': "South Mumbai Scaling",
      'desc':
          "Expanded our footprint with institutional-grade developments in elite neighborhoods.",
    },
    {
      'year': "2023",
      'title': "Ocean View",
      'desc':
          "Unveiled our signature coastal address, blending modern luxury with timeless seaside charm.",
    },
    {
      'year': "Present",
      'title': "Future Forward",
      'desc':
          "Continuing to shape spaces that endure through generations with innovation and trust.",
    },
  ];

  static const List<Map<String, dynamic>> _defaultSections = [
    {
      'title': "Our Philosophy",
      'icon': "Eye",
      'content':
          "To redefine the horizon of Mumbai by crafting iconic architectural landmarks that harmonize luxury, sustainability, and enduring value.",
    },
    {
      'title': "Our Mission",
      'icon': "Target",
      'content':
          "To deliver uncompromising quality and institutional-grade excellence in every square foot, fostering trust and a sense of belonging for our community.",
    },
    {
      'title': "Core Values",
      'icon': "ShieldCheck",
      'content':
          "Integrity, Transparency, and Innovation drive every decision we make, ensuring our legacy remains as solid as the structures we build.",
    },
  ];

  static const List<Map<String, dynamic>> _pillars = [
    {
      'title': "TRUST",
      'desc': "A DÉCADE OF UNWAVERING INTEGRITY IN EVERY STRUCTURE.",
      'icon': LucideIcons.shieldCheck,
    },
    {
      'title': "TRANSPARENCY",
      'desc': "CLEAR, HONEST COMMUNICATION AT EVERY MILESTONE.",
      'icon': LucideIcons.eye,
    },
    {
      'title': "TIMELINESS",
      'desc': "COMMITTED TO DELIVERING YOUR VISION ON SCHEDULE.",
      'icon': LucideIcons.milestone,
    },
    {
      'title': "HUMAN TOUCH",
      'desc': "PERSONALIZED SERVICE THAT PUTS YOUR NEEDS FIRST.",
      'icon': LucideIcons.heart,
    },
  ];

  @override
  void initState() {
    super.initState();
    _fetchAboutContent();
    PaintingBinding.instance.systemFonts.addListener(_fontsChanged);
  }

  /// The 4 Pillars layout is measured in the app's fonts, which Google Fonts
  /// may deliver after the first layout: work it out again when they arrive.
  void _fontsChanged() {
    if (mounted) setState(() => _pillarLayoutKey = null);
  }

  /// `GET /api/cms/about-us`, fresh on every open so pictures and text saved
  /// in the Admin Panel show straight away (backend: testing point 8). A
  /// failed reload keeps what is already on screen.
  Future<void> _fetchAboutContent() async {
    // The step icons live in the config, not in this page: re-read them too.
    // (No-op before their first load; the reload itself is deferred.) Via
    // the container, without listening: `ref.invalidate` may not be called
    // from initState, which is where the first open lands.
    ProviderScope.containerOf(
      context,
      listen: false,
    ).invalidate(_aboutTabIconsProvider);
    try {
      final apiClient = ref.read(apiClientProvider);
      final response = await apiClient.getCmsPage('about-us');
      if (!mounted) return;
      if (response.data['status'] == true) {
        setState(() {
          _cmsData = response.data['data'];
          _isLoading = false;
        });
      } else {
        setState(() => _isLoading = false);
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // As a shell's WHO WE ARE tab (in an IndexedStack) this screen stays
    // mounted, so initState runs once: re-read each time the tab opens.
    if (widget.embedded) {
      final tab = widget.shellTabIndex;
      ref.listen<int>(
        widget.shellIndexProvider ?? guestNavigationProvider,
        (previous, next) {
          if (next == tab && previous != tab) _fetchAboutContent();
        },
      );
    }
    return NavAutoHideScope(
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        extendBodyBehindAppBar: true,
        extendBody: true,
        // Bottom nav — shown only when pushed standalone (from the menu), not
        // when embedded as a shell tab (the shell provides its own nav).
        // canPop() alone is not the test: inside the guest shell the navigator
        // can still pop, so this drew a second pill over the shell's own.
        bottomNavigationBar: (!widget.embedded && Navigator.of(context).canPop())
            ? const PortalBottomNav(whoWeAre: true)
            : null,
        appBar: AppBar(
          centerTitle: true,
          title: Text(
            'WHO WE ARE',
            style: GoogleFonts.gelasio(
              color: isDark ? Colors.white : const Color(0xFF0C312B),
              fontWeight: FontWeight.bold,
              fontSize: 14,
              letterSpacing: 2,
            ),
          ),
          backgroundColor: isDark
              ? const Color(0xFF0B1026)
              : Theme.of(context).scaffoldBackgroundColor,
          flexibleSpace: ClipRRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: Container(color: Colors.transparent),
            ),
          ),
          elevation: 0,
          leadingWidth: 56,
          leading: Center(
            child: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: InkWell(
                onTap: () {
                  final shellIndex = widget.shellIndexProvider;
                  // A tab of a portal: back to the page it was opened from
                  // (ShellBackScope).
                  if (widget.embedded && ShellBackScope.goBack(context)) return;
                  if (widget.embedded && shellIndex != null) {
                    // A tab of the customer / CP / investor shell: back to that
                    // portal's Home tab.
                    ref.read(shellIndex.notifier).state = 0;
                  } else if (Navigator.of(context).canPop()) {
                    Navigator.pop(context);
                  } else {
                    ref.read(guestNavigationProvider.notifier).state = 0;
                  }
                },
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: (isDark ? Colors.white : const Color(0xFF0C312B))
                        .withOpacity(0.05),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: (isDark ? Colors.white : const Color(0xFF0C312B))
                          .withOpacity(0.08),
                    ),
                  ),
                  child: Icon(
                    LucideIcons.arrowLeft,
                    color: isDark ? Colors.white : const Color(0xFF0C312B),
                    size: 16,
                  ),
                ),
              ),
            ),
          ),
          actions: [
            Builder(
              builder: (context) => const Center(
                child: Padding(
                  padding: EdgeInsets.only(right: 12),
                  child: SideMenuButton(),
                ),
              ),
            ),
          ],
        ),
        drawer: widget.embedded ? null : const ConditionalDrawer(),
        body: Container(
          decoration: BoxDecoration(
            color: Theme.of(context).scaffoldBackgroundColor,
            gradient: isDark
                ? const RadialGradient(
                    center: Alignment.topCenter,
                    radius: 2.5,
                    colors: [Color(0xFF141B3A), Color(0xFF0B1026)],
                  )
                : null,
          ),
          child: SafeArea(
            // Edge-to-edge: content runs under the gesture bar so scrolling fills
            // the screen. Trailing padding keeps the last item reachable.
            bottom: false,
            child: Column(
              children: [
                _buildStepIndicator(),
                Expanded(
                  child: _isLoading
                      ? Center(
                          child: CircularProgressIndicator.adaptive(
                            valueColor: AlwaysStoppedAnimation<Color>(
                              isDark ? Colors.white24 : Colors.black12,
                            ),
                          ),
                        )
                      : SingleChildScrollView(
                          controller: _scrollController,
                          padding: const EdgeInsets.fromLTRB(24, 32, 24, 120),
                          child: Column(
                            children: [
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 400),
                                child: _getStepContent(),
                              ),
                              const SizedBox(height: 32),
                              _buildNavigationButtons(),
                            ],
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStepIndicator() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorScheme = Theme.of(context).colorScheme;
    final tabIcons = ref.watch(_aboutTabIconsProvider);

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 24),
      decoration: BoxDecoration(
        // No bottom rule: the strip already reads as its own band against the
        // page, and the extra full-width line under the labels was showing as
        // a second line below the icons' connector.
        color: isDark
            ? const Color(0xFF0B1026)
            : Theme.of(context).scaffoldBackgroundColor,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final totalWidth = constraints.maxWidth;
          final stepWidth = totalWidth / _steps.length;
          final progressWidth = stepWidth * _currentStep + (stepWidth / 2);

          return Stack(
            children: [
              // Background connecting line
              Positioned(
                top: 20,
                left: stepWidth / 2,
                right: stepWidth / 2,
                child: Container(
                  height: 2,
                  color: (isDark ? Colors.white : const Color(0xFF0C312B))
                      .withOpacity(0.05),
                ),
              ),
              // Animated Progress Line
              AnimatedPositioned(
                duration: const Duration(milliseconds: 500),
                curve: Curves.easeInOut,
                top: 20,
                left: stepWidth / 2,
                width: (_currentStep == 0) ? 0 : (stepWidth * _currentStep),
                child: Container(
                  height: 2,
                  color: isDark ? colorScheme.primary : _kIconGreen,
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: List.generate(_steps.length, (idx) {
                  final step = _steps[idx];
                  final isActive = _currentStep == idx;
                  final isCompleted = idx < _currentStep;

                  return Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        setState(() => _currentStep = idx);
                        _scrollController.animateTo(
                          0,
                          duration: const Duration(milliseconds: 300),
                          curve: Curves.easeOut,
                        );
                      },
                      child: Column(
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 300),
                            // Figma "Rectangle 12": the active step is a 39x39
                            // rounded square (radius 8) filled #155A4F. Inactive
                            // steps stay circles.
                            width: 39,
                            height: 39,
                            decoration: BoxDecoration(
                              // Light mode: done and upcoming steps share one
                              // cream circle, so the strip doesn't fade from
                              // dark to light across the steps.
                              color: isActive
                                  ? const Color(0xFF155A4F)
                                  : !isDark
                                  ? const Color(0xFFF4EFE3)
                                  : isCompleted
                                  ? const Color(0xFF141B3A)
                                  : Colors.white.withOpacity(0.05),
                              // Always a rectangle: the active step is a
                              // rounded square (radius 8), inactive steps use a
                              // full radius (39/2) so they read as circles.
                              // Animating radius-to-radius avoids the shape
                              // mismatch that threw a red error frame on switch.
                              shape: BoxShape.rectangle,
                              borderRadius: BorderRadius.circular(
                                isActive ? 8 : 19.5,
                              ),
                              border: Border.all(
                                color: isActive
                                    ? const Color(0xFF155A4F)
                                    : !isDark
                                    ? _kIconGreen.withOpacity(0.35)
                                    : isCompleted
                                    ? colorScheme.primary.withOpacity(0.55)
                                    : Colors.white.withOpacity(0.1),
                                width: 2,
                              ),
                            ),
                            child: _stepIcon(
                              step,
                              tabIcons,
                              color: isActive
                                  ? (isDark
                                        ? const Color(0xFF141B3A)
                                        : const Color(0xFFF4EFE3))
                                  : !isDark
                                  // Dark green, as the amenity icons.
                                  ? M4Theme.deepGreen
                                  : isCompleted
                                  ? colorScheme.primary.withOpacity(0.62)
                                  : Colors.white60,
                            ),
                          ),
                          const SizedBox(height: 8),
                          // Web parity: single line — long labels auto-shrink
                          // to fit (e.g. "CUSTOM VIEWS") instead of wrapping.
                          Padding(
                            // Gutter between neighbouring labels: without it
                            // PHILOSOPHY and CUSTOM VIEWS fill their cells edge
                            // to edge and run into each other.
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                step['label'].toString().toUpperCase(),
                                maxLines: 1,
                                softWrap: false,
                                // 9.5 so the longest name (CUSTOM VIEWS) fits
                                // its cell unscaled: FittedBox only shrinks
                                // what overflows, so a size the long labels
                                // clear is what keeps all five equal.
                                style: GoogleFonts.inter(
                                  color: isActive
                                      ? (isDark
                                            ? Colors.white
                                            : M4Theme.lightForeground)
                                      : (isDark
                                            ? Colors.white70
                                            : M4Theme.lightForeground
                                                  .withOpacity(0.72)),
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _getStepContent() {
    switch (_currentStep) {
      case 0:
        return _buildAboutStep();
      case 1:
        return _buildJourneyStep();
      case 2:
        return _buildPillarsStep();
      case 3:
        return _buildPhilosophyStep();
      case 4:
        return _buildCustomStep();
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _buildAboutStep() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      key: const ValueKey('step_0'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // media[0] = the main banner; "removed" in the Admin Panel hides it.
        if (_cmsMediaAt(0) != null) ...[
          _buildHeroCard(),
          const SizedBox(height: 48),
        ],
        _buildSectionHeader(LucideIcons.briefcase, 'OUR STORY'),
        const SizedBox(height: 24),
        _buildGlassCard(
          child: Column(
            // Stretch, so each paragraph fills the card and its text can start
            // at the left edge instead of being centred as a block.
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The Admin Panel's story (`storyParagraphs`), else the app's
              // own three paragraphs (web parity).
              for (final (i, paragraph) in _storyParagraphs().indexed) ...[
                if (i > 0) const SizedBox(height: 6),
                // Figma: Inter 400, 12px, line-height 168%, #0C312B; lines
                // run edge to edge (see _evenText).
                _evenText(
                  paragraph,
                  GoogleFonts.inter(
                    color: isDark ? Colors.white : M4Theme.figmaHeading,
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    height: 1.68,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    ).animate().fadeIn();
  }

  Widget _buildJourneyStep() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorScheme = Theme.of(context).colorScheme;
    final List milestones = (_cmsData?['milestones'] as List?) ?? _milestones;
    final markColor = isDark ? colorScheme.primary : _kIconGreen;

    return Column(
      key: const ValueKey('step_1'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(LucideIcons.milestone, 'OUR MILESTONES'),
        const SizedBox(height: 40),
        ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: milestones.length,
          itemBuilder: (context, idx) {
            final item = milestones[idx];
            // The connector runs from under the marker to the bottom of this
            // milestone. It is drawn behind the row, not stretched by an
            // IntrinsicHeight, because the even-edged description lays itself
            // out against the real width (which intrinsic sizing forbids).
            return Stack(
              children: [
                if (idx < _milestones.length - 1)
                  Positioned(
                    left: 11, // centred under the 24px marker
                    top: 24,
                    bottom: 0,
                    child: Container(
                      width: 2,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [markColor, markColor.withOpacity(0.1)],
                        ),
                      ),
                    ),
                  ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 24,
                      height: 24,
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Theme.of(context).scaffoldBackgroundColor,
                        shape: BoxShape.circle,
                        border: Border.all(color: markColor, width: 4),
                      ),
                      child: Container(
                        decoration: BoxDecoration(
                          color: markColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                    const SizedBox(width: 24),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 40, top: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item['year']!,
                              style: GoogleFonts.gelasio(
                                color: colorScheme.primary,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 2,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              item['title']!.toUpperCase(),
                              style: GoogleFonts.inter(
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF155A4F),
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.5,
                              ),
                            ),
                            const SizedBox(height: 8),
                            // Lines run edge to edge (see _evenText).
                            _evenText(
                              (item['desc'] ?? item['content'] ?? '').toString(),
                              GoogleFonts.inter(
                                color: isDark
                                    ? Colors.white70
                                    : const Color(0xFF155A4F),
                                fontSize: 12,
                                height: 1.6,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    ).animate().fadeIn();
  }

  Widget _buildPillarsStep() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorScheme = Theme.of(context).colorScheme;
    final List pillars = (_cmsData?['pillars'] as List?) ?? _pillars;
    final titleStyle = GoogleFonts.gelasio(
      color: isDark ? Colors.white : const Color(0xFF0C312B),
      fontSize: 11,
      fontWeight: FontWeight.w700,
      letterSpacing: 2,
    );
    // Readable, and shown in full: it was 9px at 68% with the letters
    // squeezed together (-0.5), and cut off after three lines with "…".
    final descStyle = GoogleFonts.inter(
      color: (isDark ? Colors.white : const Color(0xFF0C312B)).withOpacity(
        0.8,
      ),
      fontSize: 11,
      fontWeight: FontWeight.w500,
      height: 1.5,
    );

    return Column(
      key: const ValueKey('step_2'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(LucideIcons.shieldCheck, 'THE 4 PILLARS'),
        const SizedBox(height: 40),
        LayoutBuilder(
          builder: (context, constraints) {
            final layout = _pillarLayout(
              context,
              pillars,
              (constraints.maxWidth - 16) / 2,
              titleStyle,
              descStyle,
            );
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 16,
                crossAxisSpacing: 16,
                // Every card as tall as the one with the most text, so each
                // description shows in full and the cards stay equal.
                mainAxisExtent: layout.height,
              ),
              itemCount: pillars.length,
              itemBuilder: (context, idx) {
                final pillar = pillars[idx];
                final iconContent = _pillarIcon(
                  pillar['icon'],
                  idx,
                  isDark ? colorScheme.primary : _kIconGreen,
                );

                return Container(
                  // Sides: room for the lines of every card to end together
                  // (see _pillarLayout); top and bottom unchanged.
                  padding: EdgeInsets.symmetric(
                    horizontal: layout.sidePad,
                    vertical: 20,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withOpacity(0.03)
                        : const Color(0xFFF4EFE3),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isDark
                          ? Colors.white.withOpacity(0.05)
                          : Colors.black.withOpacity(0.05),
                    ),
                    boxShadow: isDark
                        ? null
                        : [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.04),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // "removed" in the Admin Panel: no icon tile at all.
                      if (iconContent != null) ...[
                        Container(
                          width: 44,
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: (isDark ? colorScheme.primary : _kIconGreen)
                                .withOpacity(0.1),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: iconContent,
                        ),
                        const SizedBox(height: 16),
                      ],
                      // A pillar title is one label and has to read as one line.
                      // Wrapping put the longest one over two lines and, having no
                      // space to break at, split it mid-word ("TRANSPARE / NCY").
                      // The grid fixes each cell's width, so the title keeps its
                      // designed size whenever it fits and scales down just enough
                      // when it does not — at any card width and any system font
                      // size, and whatever length a CMS-supplied title is.
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          pillar['title'].toString().toUpperCase(),
                          maxLines: 1,
                          softWrap: false,
                          textAlign: TextAlign.center,
                          style: titleStyle,
                        ),
                      ),
                      const SizedBox(height: 8),
                      // Every line (the last too) starts at the same place,
                      // all but the last end together, and the block is
                      // centred (see _evenText / ArticleText.evenBlock).
                      _evenText(
                        _pillarDesc(pillar),
                        descStyle,
                        align: TextAlign.center,
                        evenBlock: true,
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ],
    ).animate().fadeIn();
  }

  /// [_evenText]'s blocks: the copy split at blank lines, each trimmed.
  List<String> _evenBlocks(String text) => text
      .replaceAll('\r\n', '\n')
      .split(RegExp(r'\n[ \t]*\n+'))
      .map((b) => b.trim())
      .where((b) => b.isNotEmpty)
      .toList();

  /// The height [_evenText] takes for [text] at [width]: the same blocks,
  /// line breaks and spacing it draws with (ArticleText.balancedHeight), at
  /// the phone's text size. [at] is where the text will sit, for the default
  /// text style it inherits there.
  double _evenTextHeight(
    BuildContext at,
    String text,
    TextStyle style,
    double width, {
    TextAlign align = TextAlign.start,
    bool evenBlock = false,
  }) {
    final scaler = MediaQuery.textScalerOf(at);
    final direction = Directionality.of(at);
    final inherited = DefaultTextStyle.of(at).style;
    final blankLine = (style.fontSize ?? 14) * (style.height ?? 1.0);
    final blocks = _evenBlocks(text);
    var height = 0.0;
    for (var i = 0; i < blocks.length; i++) {
      if (i > 0) height += blankLine;
      height += ArticleText.balancedHeight(
        blocks[i].split('\n').join('\n\n'),
        style: style,
        maxWidth: width,
        direction: direction,
        textScaler: scaler,
        textAlign: align,
        paragraphGap: 0,
        inheritedStyle: inherited,
        evenBlock: evenBlock,
      );
    }
    return height;
  }

  /// A pillar's description as shown (`pillars[].desc`, trimmed).
  String _pillarDesc(dynamic pillar) =>
      (pillar['desc'] ?? '').toString().replaceAll('\r\n', '\n').trim();

  /// Whether [_evenText] with `evenBlock` sets [text] at [width] with every
  /// line but the last ending together without splitting a word (see
  /// ArticleText.evenBlockIsEven) — used to give the cards more room before
  /// any word is split.
  bool _evenTextIsEven(
    BuildContext at,
    String text,
    TextStyle style,
    double width,
  ) {
    final scaler = MediaQuery.textScalerOf(at);
    final direction = Directionality.of(at);
    return _evenBlocks(text).every(
      (block) => ArticleText.evenBlockIsEven(
        block.split('\n').join('\n\n'),
        style: style,
        maxWidth: width,
        direction: direction,
        textScaler: scaler,
        allowHyphens: false,
      ),
    );
  }

  /// The 4 Pillars cards' side padding and height.
  ///
  /// Side padding: the largest of [_kPillarSidePaddings] at which the text
  /// of every card comes out even — each line but the last ending with the
  /// others, at the phone's own font and text size. The "Touch" text needs
  /// about 16px more room than 20px padding leaves: its first line can only
  /// end evenly once "Building human connections" fits. When no padding
  /// does it, the usual 20 — and the text that cannot end evenly in whole
  /// words gets a long word split instead (ArticleText.evenBlock).
  ///
  /// Height: the tallest card's content (icon tile, title, text), the text
  /// measured with the even-edged layout's own breaks (plain wrapping
  /// under-counted its lines and the cards overflowed).
  ///
  /// [at] is the grid's own context: its default text style is the one the
  /// cards' text inherits (this State's context sits above the Scaffold).
  ({double sidePad, double height}) _pillarLayout(
    BuildContext at,
    List pillars,
    double cardWidth,
    TextStyle titleStyle,
    TextStyle descStyle,
  ) {
    const vPad = 20.0 + 1.0; // the card's top/bottom padding and border
    final scaler = MediaQuery.textScalerOf(at);
    final direction = Directionality.of(at);
    final inherited = DefaultTextStyle.of(at).style;
    // Laying out the even-length lines tries several measures: work it out
    // once per text, width and text size, not on every rebuild.
    final key = Object.hashAll([
      cardWidth,
      scaler,
      direction,
      inherited,
      titleStyle,
      descStyle,
      for (final pillar in pillars) ...[
        pillar['title']?.toString(),
        pillar['desc']?.toString(),
        pillar['icon'] is String ? pillar['icon'] : pillar['icon'] != null,
      ],
    ]);
    if (key == _pillarLayoutKey) return _pillarLayoutValue;
    var sidePad = _kPillarSidePaddings.first;
    for (final pad in _kPillarSidePaddings) {
      final width = cardWidth - 2 * (pad + 1);
      if (width > 0 &&
          pillars.every(
            (pillar) =>
                _evenTextIsEven(at, _pillarDesc(pillar), descStyle, width),
          )) {
        sidePad = pad;
        break;
      }
    }
    final textWidth = cardWidth - 2 * (sidePad + 1);
    if (textWidth <= 0) return (sidePad: sidePad, height: 0);
    var tallest = 0.0;
    for (final pillar in pillars) {
      final rawIcon = pillar['icon'];
      final hasIcon = !(rawIcon is String &&
          rawIcon.trim().toLowerCase() == 'removed');
      final title = TextPainter(
        text: TextSpan(
          text: pillar['title'].toString().toUpperCase(),
          // As the title's Text resolves it (inherits its line height).
          style: inherited.merge(titleStyle),
        ),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final desc = _evenTextHeight(
        at,
        _pillarDesc(pillar),
        descStyle,
        textWidth,
        align: TextAlign.center,
        evenBlock: true,
      );
      final h = (hasIcon ? 44 + 16 : 0) + title.height + 8 + desc;
      title.dispose();
      if (h > tallest) tallest = h;
    }
    // +1 so sub-pixel rounding can never make the content a hair too tall.
    _pillarLayoutKey = key;
    return _pillarLayoutValue = (
      sidePad: sidePad,
      height: tallest + 2 * vPad + 1,
    );
  }

  Widget _buildPhilosophyStep() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final List sections = (_cmsData?['sections'] as List?) ?? _defaultSections;

    return Column(
      key: const ValueKey('step_3'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(LucideIcons.eye, 'OUR PHILOSOPHY'),
        const SizedBox(height: 40),
        ...sections.map(
          (section) => Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: _buildPhilosophyCard(Map<String, dynamic>.from(section)),
          ),
        ),
      ],
    ).animate().fadeIn();
  }

  Widget _buildCustomStep() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      key: const ValueKey('step_4'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(LucideIcons.sparkles, _customLabel('heading')),
        // 24, matching the OUR STORY step's header-to-card gap.
        const SizedBox(height: 24),
        _buildPhilosophyQuote(),
        const SizedBox(height: 32),
        // Lines run edge to edge; the last one stays centred.
        _evenText(
          _customLabel('intro'),
          align: TextAlign.center,
          // Was 11px at 60% — too faint to read on the cream page.
          GoogleFonts.inter(
            color: (isDark ? Colors.white : M4Theme.lightForeground)
                .withOpacity(0.82),
            fontSize: 13,
            fontWeight: FontWeight.w500,
            height: 1.8,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 40),
        // Backend-driven (web parity): the living room and kitchen pictures
        // are CMS media[1] and media[2] (media[0] is the About banner), so an
        // Admin Panel change reflects here.
        _buildRoomPictures(),
        const SizedBox(height: 40),
        _buildFinalCTA(),
      ],
    ).animate().fadeIn();
  }

  Widget _buildPhilosophyQuote() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorScheme = Theme.of(context).colorScheme;
    // Card chrome comes from the same builder the OUR STORY card uses, so the
    // surface, radius, padding, border and shadow can never drift apart.
    return _buildGlassCard(
      // Same treatment as the OUR STORY card: centred, EB Garamond at 15,
      // full-strength foreground, upright rather than italic.
      child: Column(
        // Stretch, so the body copy fills the card and starts at its left
        // edge; the label above keeps its own centred alignment.
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _customLabel('quoteTitle'),
            textAlign: TextAlign.center,
            style: GoogleFonts.gelasio(
              color: colorScheme.primary,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 2,
            ),
          ),
          const SizedBox(height: 16),
          // Sentence case, like the OUR STORY copy: at the same 15pt, all
          // caps render a size larger because every glyph sits at cap
          // height, so the case is what made this card look bigger.
          // The Admin Panel's `customViewsText`, else the app's own.
          _evenText(
            _quoted(_customViewsText()),
            // Figma: Inter 400, 12px, line-height 168%, #0C312B — same body
            // spec as the OUR STORY card; lines run edge to edge.
            GoogleFonts.inter(
              color: isDark ? Colors.white : M4Theme.figmaHeading,
              fontSize: 12,
              fontWeight: FontWeight.w400,
              height: 1.68,
            ),
          ),
        ],
      ),
    );
  }

  /// The CMS `media[i]` picture: [0] main banner, [1] living room, [2] kitchen.
  /// Per the backend:
  /// - an uploaded path → its URL ([_cmsImageUrl]);
  /// - "removed" → null: the admin took the picture out, so it is hidden;
  /// - empty or missing → '': the app's default picture is shown.
  String? _cmsMediaAt(int i) {
    final media = _cmsData?['media'];
    final s = (media is List && i >= 0 && i < media.length)
        ? (media[i]?.toString().trim() ?? '')
        : '';
    if (s.toLowerCase() == 'removed') return null;
    return _cmsImageUrl(s);
  }

  /// A CMS picture value as a loadable URL, or '' when it is not one. An
  /// `/uploads/media/` path is loaded straight from the media bucket (the API
  /// host would answer it with a 302 redirect there).
  String _cmsImageUrl(String s) {
    if (s.startsWith('http') || s.startsWith('data:')) return s;
    if (s.startsWith('/uploads')) {
      final direct = directUploadUrl(s);
      return direct.isNotEmpty
          ? direct
          : ref.read(apiClientProvider).resolveUrl(s);
    }
    return '';
  }

  /// A step's icon (`aboutTabIcons[step id]`), by the web's rule: an uploaded
  /// picture or a known icon name; anything else (empty, unknown, "removed")
  /// that step's default icon. Nothing until the config has answered once,
  /// so the default icons never flash up before the admin's.
  ///
  /// Every icon is drawn in [color] (dark green; cream on the filled active
  /// step, where green would vanish) and an uploaded picture is drawn bold
  /// (see [_kStepIconStroke]).
  Widget? _stepIcon(
    Map<String, dynamic> step,
    AsyncValue<Map<String, dynamic>> tabIcons, {
    required Color color,
  }) {
    if (tabIcons.isLoading && !tabIcons.hasValue) return null;
    // Lucide glyphs carry their own inner margin: 22 matches a 24 picture.
    final fallback = Icon(step['icon'] as IconData, color: color, size: 22);
    final raw = tabIcons.valueOrNull?[step['id']];
    final s = raw is String ? raw.trim() : '';
    if (s.isEmpty) return fallback;
    final url = _cmsImageUrl(s);
    if (url.isNotEmpty) {
      // The picture in [color], its alpha raised: dark, even line art.
      final tint = ColorFilter.matrix(<double>[
        0, 0, 0, 0, color.r * 255.0, //
        0, 0, 0, 0, color.g * 255.0, //
        0, 0, 0, 0, color.b * 255.0, //
        0, 0, 0, _kStepIconAlphaGain * color.a, 0,
      ]);
      const d = _kStepIconStroke;
      // Centred: the step circle hands its child a tight size, which would
      // stretch the picture over the whole circle (an Icon centres itself).
      return Center(
        child: SizedBox(
          width: _kStepIconSize,
          height: _kStepIconSize,
          child: CachedNetworkImage(
            // The backend's small copy (image_variants.dart).
            imageUrl: sizedImageUrl(url, ImageSize.thumb),
            memCacheWidth: 128,
            fit: BoxFit.contain,
            fadeInDuration: Duration.zero,
            fadeOutDuration: Duration.zero,
            placeholder: (c, u) => const SizedBox.shrink(),
            errorWidget: (c, u, e) => fallback,
            // Bold: the drawing painted again a fraction of a point left,
            // right, up and down, which widens every line evenly.
            imageBuilder: (c, provider) => Stack(
              fit: StackFit.expand,
              children: [
                for (final o in const [
                  Offset(-d, 0),
                  Offset(d, 0),
                  Offset(0, -d),
                  Offset(0, d),
                  Offset.zero,
                ])
                  Transform.translate(
                    offset: o,
                    child: ColorFiltered(
                      colorFilter: tint,
                      child: Image(image: provider, fit: BoxFit.contain),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    final named = _namedIcon(s);
    return named == null ? fallback : Icon(named, color: color, size: 22);
  }

  /// Body copy with even edges: each line runs edge to edge through small,
  /// capped letter and word spacing (ArticleText's balanced justify; plain
  /// justify opened big gaps between words on a phone width), never behind a
  /// "Read more". The admin's own line breaks stay: each line starts a new
  /// paragraph, and a blank line still leaves a blank line. A paragraph's
  /// last line keeps its natural spacing, centred for centred copy.
  ///
  /// [evenBlock] (centred copy in a narrow card): a centred block whose
  /// lines all start together and, but for the last, end together — see
  /// ArticleText.evenBlock.
  Widget _evenText(
    String text,
    TextStyle style, {
    TextAlign align = TextAlign.start,
    bool evenBlock = false,
  }) {
    final blocks = _evenBlocks(text);
    final blankLine = (style.fontSize ?? 14) * (style.height ?? 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < blocks.length; i++) ...[
          if (i > 0) SizedBox(height: blankLine),
          ArticleText(
            text: blocks[i].split('\n').join('\n\n'),
            style: style,
            linkColor: style.color ?? _kIconGreen,
            collapsedLines: _kNeverCollapse,
            textAlign: align,
            paragraphGap: 0,
            balancedJustify: true,
            evenBlock: evenBlock,
          ),
        ],
      ],
    );
  }

  /// The icon for a name the web knows (ShieldCheck, Eye, Target, Users,
  /// Award, Trophy, Milestone, Sparkles, Compass, Heart, Briefcase), or null.
  IconData? _namedIcon(String name) {
    final icon = _getIconData(name);
    return icon == LucideIcons.helpCircle ? null : icon;
  }

  static const List<String> _defaultStory = [
    'M4 Family, with over a decade of excellence in Mumbai’s real estate landscape, has established itself as a trusted name in premium residential development.',
    'Renowned for delivering homes that blend contemporary design with enduring quality, we take pride in creating spaces that inspire modern living while retaining timeless value.',
    'Every development we undertake reflects meticulous planning, uncompromising quality, and a commitment to delivering on promises. From Aura Heights to our latest offering Ocean View, we continue to redefine what it means to call a place home.',
  ];

  static const String _defaultCustomViewsText =
      "At M4 Family, we believe that luxury is deeply personal. Our 'Custom Views' philosophy ensures that every resident's perspective is valued, allowing for a collaborative approach to creating living spaces that reflect individual lifestyles and aspirations. We invite you to explore our bespoke personalisation options, where your vision meets our architectural excellence.";

  /// OUR STORY: the Admin Panel's `storyParagraphs`, else the app's own
  /// three. Each in quotes, as on the web.
  List<String> _storyParagraphs() {
    final raw = _cmsData?['storyParagraphs'];
    final fromCms = raw is List
        ? raw.map(_plainText).where((p) => p.isNotEmpty).toList()
        : const <String>[];
    return (fromCms.isEmpty ? _defaultStory : fromCms).map(_quoted).toList();
  }

  /// The Custom Views step's headings and buttons, until the admin sets them.
  static const _defaultCustomLabels = {
    'heading': 'INTERACTIVE LIVING',
    'quoteTitle': 'CUSTOM VIEWS',
    'intro':
        "EXPERIENCE THE FUTURE OF HOME PERSONALISATION. OUR PROPRIETARY CUSTOM VIEWS SUITE ALLOWS YOU TO VISUALISE AND CRAFT YOUR DREAM SPACE BEFORE IT'S EVEN BUILT.",
    'cardTitle': 'YOUR DESIGN JOURNEY',
    'cardSubtitle': 'PERSONALISE EVERY DETAIL',
    'cardText':
        'CHOOSE YOUR MATERIALS, EXPLORE CONFIGURATIONS, AND SEE YOUR VISION COME TO LIFE WITH M4 CUSTOM VIEWS.',
    'enquireButton': 'ENQUIRE FOR CUSTOM VIEWS',
    'openButton': 'CUSTOM VIEWS',
  };

  /// `customViewsLabels[key]` from the Admin Panel, in capitals like the rest
  /// of this step; empty or missing: the app's own.
  String _customLabel(String key) {
    final labels = _cmsData?['customViewsLabels'];
    final s = labels is Map ? _plainText(labels[key]) : '';
    return s.isNotEmpty ? s.toUpperCase() : _defaultCustomLabels[key]!;
  }

  /// The Custom Views card text: `customViewsText`, else the app's own.
  String _customViewsText() {
    final s = _plainText(_cmsData?['customViewsText']);
    return s.isNotEmpty ? s : _defaultCustomViewsText;
  }

  /// Admin text as the web page shows it: a run of spaces or line breaks
  /// reads as one space (the saved story ends in two line breaks).
  String _plainText(Object? v) =>
      (v?.toString() ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

  /// Wrapped in quotes as on the web, unless it already starts with one.
  String _quoted(String s) =>
      s.startsWith('"') || s.startsWith('“') ? s : '"$s"';

  /// A pillar's icon (`pillars[].icon`), by the backend's rule: an icon name
  /// (ShieldCheck, Eye, Milestone, Heart, …) or an uploaded picture path;
  /// "removed" → null (no icon); empty → that pillar's default icon.
  Widget? _pillarIcon(dynamic raw, int idx, Color color) {
    final fallback = Icon(
      _pillars[idx % _pillars.length]['icon'] as IconData,
      color: color,
      size: 22,
    );
    if (raw is IconData) return Icon(raw, color: color, size: 22);
    final s = raw?.toString().trim() ?? '';
    if (s.toLowerCase() == 'removed') return null;
    if (s.isEmpty) return fallback;
    final url = _cmsImageUrl(s);
    if (url.isNotEmpty) {
      return CachedNetworkImage(
        // The backend's small copy (image_variants.dart).
        imageUrl: sizedImageUrl(url, ImageSize.thumb),
        width: 24,
        height: 24,
        fit: BoxFit.contain,
        fadeInDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        placeholder: (c, u) => const SizedBox.shrink(),
        errorWidget: (c, u, e) => fallback,
      );
    }
    return Icon(_getIconData(s), color: color, size: 22);
  }

  /// The app's own default picture: the brand gradient with a faint M4 mark
  /// (what the banner has always shown without an upload).
  Widget _defaultPicturePanel({double markSize = 120}) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0C312B), Color(0xFF07201C), Color(0xFF040E0C)],
          stops: [0.0, 0.55, 1.0],
        ),
      ),
      child: Center(
        child: Text(
          'M4',
          style: GoogleFonts.gelasio(
            color: Colors.white.withOpacity(0.06),
            fontSize: markSize,
            fontWeight: FontWeight.w700,
            height: 1,
          ),
        ),
      ),
    );
  }

  /// media[1] (living room) and media[2] (kitchen), side by side. A removed
  /// picture is left out and the other takes the full width; an empty one
  /// shows its default ([defaultAsset], or the branded panel).
  Widget _buildRoomPictures() {
    const slots = [
      (index: 1, defaultAsset: 'assets/custom_view_1.png'),
      (index: 2, defaultAsset: null),
    ];
    final pictures = <Widget>[];
    for (final slot in slots) {
      final url = _cmsMediaAt(slot.index);
      if (url == null) continue;
      pictures.add(_buildPromoImage(url, defaultAsset: slot.defaultAsset));
    }
    if (pictures.isEmpty) return const SizedBox.shrink();
    return Row(
      children: [
        for (var i = 0; i < pictures.length; i++) ...[
          if (i > 0) const SizedBox(width: 16),
          Expanded(child: pictures[i]),
        ],
      ],
    );
  }

  Widget _buildHeroCard() {
    // Backend-driven (web parity): the hero shows the CMS media[0] banner (the
    // branded "M4 GROUP" image), so an Admin Panel change reflects here. No
    // text is overlaid on it: the "ABOUT M4" title was removed by request.
    // Only built when media[0] is not "removed"; '' = the default panel.
    final heroImg = _cmsMediaAt(0) ?? '';
    return Container(
      height: 200,
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(40),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0C312B), Color(0xFF07201C), Color(0xFF040E0C)],
          stops: [0.0, 0.55, 1.0],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.25),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(40),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Backend banner image (media[0]); falls back to the gradient panel
            // + faint M4 watermark when the CMS has no image.
            if (heroImg.isNotEmpty)
              CachedNetworkImage(
                fadeInDuration: Duration.zero,
                fadeOutDuration: Duration.zero,
                memCacheWidth: 1080,
                // The backend's 1920 px copy (image_variants.dart).
                imageUrl: sizedImageUrl(heroImg, ImageSize.large),
                fit: BoxFit.cover,
                placeholder: (c, u) => blurPlaceholder(
                  heroImg,
                  orElse: const SizedBox.shrink(),
                ),
                // A picture that fails to load falls back to the default.
                errorWidget: (c, u, e) => _defaultPicturePanel(),
              )
            else
              Center(
                child: Text(
                  'M4',
                  style: GoogleFonts.gelasio(
                    color: Colors.white.withOpacity(0.06),
                    fontSize: 120,
                    fontWeight: FontWeight.w700,
                    height: 1,
                  ),
                ),
              ),
            // Bottom scrim, part of the banner's look.
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black.withOpacity(0.25),
                      Colors.black.withOpacity(0.7),
                    ],
                    stops: const [0.0, 0.5, 1.0],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(IconData icon, String title) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          // A flat, solid tile: no backdrop blur and no drop shadow. The blur
          // re-sampled the page behind it while scrolling, so the icon seemed
          // to shift and dip as the content moved.
          decoration: BoxDecoration(
            color: isDark
                ? Colors.black.withOpacity(0.8)
                : const Color(0xFFF4EFE3),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: (isDark ? Colors.white : const Color(0xFF0C312B))
                  .withOpacity(0.05),
            ),
          ),
          child: Center(
            // Brand green, matching the step marks above.
            child: Icon(
              icon,
              color: isDark
                  ? colorScheme.primary.withOpacity(0.62)
                  : _kIconGreen,
              size: 18,
            ),
          ),
        ),
        const SizedBox(width: 16),
        // Takes the width left beside the icon instead of pushing past the
        // edge once a larger system font makes it wider.
        Flexible(
          child: Text(
            title,
            style: GoogleFonts.gelasio(
              color: isDark ? Colors.white : const Color(0xFF0C312B),
              fontSize: 18,
              fontWeight: FontWeight.w700,
              letterSpacing: -1,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildGlassCard({required Widget child}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withOpacity(0.04)
            : const Color(0xFFF4EFE3),
        borderRadius: BorderRadius.circular(40),
        border: Border.all(
          color: isDark
              ? Colors.white.withOpacity(0.05)
              : Colors.black.withOpacity(0.05),
        ),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withOpacity(0.04),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: child,
    );
  }

  // Web parity: IconMap[section.icon] || Users (matches AboutContent.tsx).
  // The web's map has all eleven names; Eye, Milestone, Heart and Briefcase
  // were missing here, so "Our Vision" (icon Eye) showed the people icon.
  IconData _sectionIcon(String? name) =>
      _namedIcon(name ?? '') ?? LucideIcons.users;

  /// A section's icon (`sections[].icon`): an uploaded picture fills the
  /// tile (32px inside the 48px tile, as on the web), else the named icon.
  /// Both in [color]: the picture's own dark grey-green line art stood out
  /// next to the green named icons ("Our Vision", "Our Mission").
  Widget _sectionIconWidget(dynamic raw, Color color) {
    final s = raw?.toString().trim() ?? '';
    final fallback = Icon(_sectionIcon(s), color: color, size: 22);
    final url = _cmsImageUrl(s);
    if (url.isEmpty) return fallback;
    return CachedNetworkImage(
      // The backend's small copy (image_variants.dart).
      imageUrl: sizedImageUrl(url, ImageSize.thumb),
      width: 32,
      height: 32,
      fit: BoxFit.contain,
      // The drawing in [color], its transparency kept (the uploads are line
      // art on a transparent background).
      color: color,
      colorBlendMode: BlendMode.srcIn,
      fadeInDuration: Duration.zero,
      fadeOutDuration: Duration.zero,
      placeholder: (c, u) => const SizedBox.shrink(),
      errorWidget: (c, u, e) => fallback,
    );
  }

  Widget _buildPhilosophyCard(Map<String, dynamic> section) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorScheme = Theme.of(context).colorScheme;
    return _buildGlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  // Flat tile with a subtle border, no drop shadow (same as
                  // the section header icons).
                  color: isDark
                      ? Colors.white.withOpacity(0.06)
                      : const Color(0xFFF4EFE3),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: colorScheme.primary.withOpacity(0.1),
                  ),
                ),
                child: Center(
                  child: _sectionIconWidget(
                    section['icon'],
                    isDark ? colorScheme.primary : _kIconGreen,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      section['title'].toString().toUpperCase(),
                      style: GoogleFonts.inter(
                        color: isDark ? Colors.white : const Color(0xFF155A4F),
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      width: 32,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colorScheme.primary.withOpacity(0.4),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          // Lines run edge to edge; the admin's line breaks are kept.
          _evenText(
            section['content'].toString().toUpperCase(),
            // Web parity: lighter, less heavy body copy inside the card.
            GoogleFonts.inter(
              color: (isDark ? Colors.white : const Color(0xFF0C312B))
                  .withOpacity(0.5),
              fontSize: 11,
              fontWeight: FontWeight.w600,
              height: 1.6,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }

  /// A square picture card. An empty [url] (or one that fails to load) shows
  /// the default: [defaultAsset] when given, else the branded panel. While
  /// the CMS is still loading a plain tint stands in, so the default does not
  /// flash before the admin's picture.
  Widget _buildPromoImage(String url, {String? defaultAsset}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    Widget fallback() => defaultAsset != null
        ? Image.asset(
            defaultAsset,
            fit: BoxFit.cover,
            errorBuilder: (c, e, s) => _defaultPicturePanel(markSize: 48),
          )
        : _defaultPicturePanel(markSize: 48);
    final Widget picture = url.isNotEmpty
        ? CachedNetworkImage(
            fadeInDuration: Duration.zero,
            fadeOutDuration: Duration.zero,
            memCacheWidth: 1080,
            // The backend's card-size copy (image_variants.dart).
            imageUrl: sizedImageUrl(url, ImageSize.card),
            fit: BoxFit.cover,
            placeholder: (context, _) => blurPlaceholder(
              url,
              orElse: Container(color: Colors.black12),
            ),
            errorWidget: (context, url, error) => fallback(),
          )
        : (_cmsData == null && _isLoading)
        ? Container(color: Colors.black12)
        : fallback();
    return AspectRatio(
      aspectRatio: 1,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDark
                ? Colors.white.withOpacity(0.1)
                : Colors.black.withOpacity(0.05),
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: picture,
        ),
      ),
    );
  }

  Widget _buildFinalCTA() {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        // M4 deep green, not black - the card sits on the cream page.
        color: const Color(0xFF0C312B),
        borderRadius: BorderRadius.circular(48),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0C312B).withValues(alpha: 0.22),
            blurRadius: 32,
            spreadRadius: -8,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(48),
        child: Stack(
          children: [
            Positioned(
              top: -100,
              right: -100,
              child: Container(
                width: 300,
                height: 300,
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    colors: [
                      colorScheme.primary.withOpacity(0.15),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(40),
              child: Column(
                children: [
                  Text(
                    _customLabel('cardTitle'),
                    textAlign: TextAlign.center,
                    style: GoogleFonts.gelasio(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -1,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _customLabel('cardSubtitle'),
                    textAlign: TextAlign.center,
                    style: GoogleFonts.gelasio(
                      color: Colors.white.withOpacity(0.68),
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 2,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    _customLabel('cardText'),
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      color: Colors.white.withOpacity(0.7),
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      height: 1.6,
                      letterSpacing: 0.2,
                    ),
                  ),
                  const SizedBox(height: 32),
                  SizedBox(
                    width: double.infinity,
                    height: 64,
                    child: ElevatedButton(
                      onPressed: () {
                        final authState = ref.read(authProvider);
                        final role =
                            authState.user?['role']?.toString().toLowerCase() ??
                            '';
                        if (authState.status == AuthStatus.authenticated &&
                            (role == 'cp' || role == 'investor')) {
                          // CP and investor have their own Custom Views page;
                          // the customer shell's tab 6 is not theirs.
                          context.push(
                            role == 'cp'
                                ? '/cp/custom-views'
                                : '/investor/custom-views',
                          );
                        } else if (authState.status ==
                            AuthStatus.authenticated) {
                          // Update navigation state to Custom Views (index 6)
                          ref.read(navigationProvider.notifier).state = 6;

                          // If this screen was pushed onto the navigator stack,
                          // we need to pop back to the shell to see the tab switch.
                          // As the shell's own tab there is nothing to pop —
                          // popping would close the shell itself.
                          if (!widget.embedded) {
                            while (Navigator.of(context).canPop()) {
                              Navigator.of(context).pop();
                            }
                          }
                        } else {
                          _showCustomEnquiryForm(context);
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF0C312B),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                        elevation: 0,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // 'ENQUIRE FOR CUSTOM VIEWS' at letterSpacing 1 is
                          // wider than the button on a 361dp screen; let it
                          // shrink rather than run past the edge. At the width
                          // it was drawn for nothing is scaled.
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                ref.read(authProvider).status ==
                                        AuthStatus.authenticated
                                    ? _customLabel('openButton')
                                    : _customLabel('enquireButton'),
                                style: GoogleFonts.inter(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 11,
                                  letterSpacing: 1,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          const Icon(LucideIcons.chevronRight, size: 16),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showCustomEnquiryForm(BuildContext context) {
    String? submitError;
    showM4Dialog(
      context: context,
      barrierColor: Colors.black.withOpacity(0.6),
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          // Web parity: a centered floating card with margins on every edge,
          // rounded on all corners — not a full-width bottom sheet.
          return Dialog(
            backgroundColor: isDark
                ? const Color(0xFF141B3A)
                : const Color(0xFFF4EFE3),
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 44,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
            ),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.82,
              ),
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              'CUSTOM PERSONALISATION',
                              style: GoogleFonts.inter(
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF155A4F),
                                fontWeight: FontWeight.w600,
                                fontSize: 17,
                                letterSpacing: -0.3,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: Icon(
                              LucideIcons.x,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0C312B),
                              size: 20,
                            ),
                            onPressed: () => Navigator.pop(context),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Enter your details to receive our premium personalisation catalog and schedule a consultation.',
                        style: GoogleFonts.inter(
                          color: isDark
                              ? Colors.white54
                              : const Color(0xFF163A2C).withValues(alpha: 0.78),
                          fontSize: 12,
                          height: 1.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 32),

                      _buildFieldLabel('FULL NAME'),
                      _buildTextField(
                        _nameController,
                        'Enter Full Name',
                        LucideIcons.user,
                        keyboardType: TextInputType.name,
                        inputFormatters: Validators.nameFormatters,
                      ),
                      const SizedBox(height: 20),

                      _buildFieldLabel('PHONE NUMBER'),
                      _buildTextField(
                        _phoneController,
                        'Enter Mobile Number',
                        LucideIcons.phone,
                        keyboardType: TextInputType.phone,
                        inputFormatters: Validators.phoneFormatters,
                      ),
                      const SizedBox(height: 20),

                      _buildFieldLabel('EMAIL ADDRESS (OPTIONAL)'),
                      _buildTextField(
                        _emailController,
                        'Enter Email Address',
                        LucideIcons.mail,
                        keyboardType: TextInputType.emailAddress,
                        inputFormatters: Validators.emailFormatters,
                      ),
                      const SizedBox(height: 40),

                      if (submitError != null) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFC65B46).withOpacity(0.12),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: const Color(0xFFC65B46).withOpacity(0.4),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                LucideIcons.alertCircle,
                                color: Color(0xFFC65B46),
                                size: 18,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  submitError!,
                                  style: GoogleFonts.inter(
                                    color: const Color(0xFFC65B46),
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],

                      SizedBox(
                        width: double.infinity,
                        height: 60,
                        child: ElevatedButton(
                          onPressed: _isSubmitting
                              ? null
                              : () async {
                                  final vErr =
                                      Validators.nameError(
                                        _nameController.text,
                                        field: 'name',
                                      ) ??
                                      Validators.phoneError(
                                        _phoneController.text,
                                      ) ??
                                      (_emailController.text.trim().isEmpty
                                          ? null
                                          : Validators.emailError(
                                              _emailController.text,
                                            ));
                                  if (vErr != null) {
                                    // Above the popup, not behind it.
                                    _showTopToast(context, vErr);
                                    return;
                                  }

                                  setModalState(() {
                                    _isSubmitting = true;
                                    submitError = null;
                                  });
                                  try {
                                    final apiClient = ref.read(
                                      apiClientProvider,
                                    );
                                    // Web parity: this is a lead enquiry, so it
                                    // posts to /api/leads (submitLead), not
                                    // /api/custom-views (which expects a full
                                    // customization payload and 400s for a plain
                                    // enquiry). Backend: without `interest` it is
                                    // filed as "General Enquiry"; `source` is the
                                    // screen, shown to the admin as "Sent from".
                                    await apiClient.submitLead({
                                      'name': _nameController.text.trim(),
                                      'phone': _phoneController.text.trim(),
                                      'email': _emailController.text.trim(),
                                      'interest': 'Custom Views',
                                      'source': 'App - Custom Views',
                                    });

                                    if (context.mounted) {
                                      // Raised before the pop so it is anchored
                                      // to the root overlay, and shown above
                                      // the popup either way.
                                      _showTopToast(
                                        context,
                                        'Enquiry submitted successfully! We will contact you soon.',
                                        success: true,
                                      );
                                      Navigator.pop(context);
                                      _nameController.clear();
                                      _phoneController.clear();
                                      _emailController.clear();
                                    }
                                  } catch (e) {
                                    // Show a short, friendly error INSIDE the
                                    // dialog (on top) instead of dumping the raw
                                    // DioException in a giant toast behind it.
                                    setModalState(
                                      () => submitError =
                                          'Could not submit right now. Please check your details and try again.',
                                    );
                                  } finally {
                                    if (context.mounted)
                                      setModalState(
                                        () => _isSubmitting = false,
                                      );
                                  }
                                },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: isDark
                                ? Colors.white
                                : const Color(0xFF0C312B),
                            foregroundColor: isDark
                                ? Colors.black
                                : const Color(0xFFF4EFE3),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20),
                            ),
                          ),
                          child: _isSubmitting
                              ? SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator.adaptive(
                                    strokeWidth: 2,
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      Theme.of(context).scaffoldBackgroundColor,
                                    ),
                                  ),
                                )
                              : Text(
                                  'SEND REQUEST',
                                  style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w400,
                                    fontSize: 12,
                                    letterSpacing: 2,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFieldLabel(String label) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 10),
      child: Text(
        label,
        style: GoogleFonts.inter(
          color: isDark ? Colors.white54 : const Color(0xFF163A2C),
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _buildTextField(
    TextEditingController controller,
    String hint,
    IconData icon, {
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Web parity: plain light-filled input, no leading icon, and a gold
    // border only while focused (matches the reference popup).
    // M4 palette: cream field on the cream sheet, hairline border, green ink -
    // the gold fill made the inputs read as solid yellow blocks.
    final fill = isDark
        ? Colors.white.withOpacity(0.04)
        : const Color(0xFFF4EFE3);
    final baseBorder = isDark
        ? Colors.white.withOpacity(0.06)
        : const Color(0xFFD4CFBC);
    const focus = Color(0xFF163A2C);
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      style: GoogleFonts.inter(
        color: isDark ? Colors.white : const Color(0xFF163A2C),
        fontSize: 15,
        fontWeight: FontWeight.w500,
      ),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: GoogleFonts.inter(
          color: isDark
              ? Colors.white38
              : const Color(0xFF163A2C).withValues(alpha: 0.5),
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        filled: true,
        fillColor: fill,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 20,
          vertical: 18,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: baseBorder, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: focus, width: 1),
        ),
      ),
    );
  }

  Widget _buildNavigationButtons() {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Row(
      children: [
        if (_currentStep > 0)
          Expanded(
            flex: 1,
            child: Padding(
              padding: const EdgeInsets.only(right: 12),
              child: OutlinedButton(
                onPressed: () {
                  setState(() => _currentStep--);
                  _scrollController.animateTo(
                    0,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOut,
                  );
                },
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  side: BorderSide(
                    color: isDark ? Colors.white24 : Colors.black26,
                    width: 1.5,
                  ),
                ),
                child: Text(
                  'BACK',
                  style: GoogleFonts.gelasio(
                    color: isDark ? Colors.white : const Color(0xFF0C312B),
                    fontWeight: FontWeight.w700,
                    fontSize: 10,
                    letterSpacing: 2,
                  ),
                ),
              ),
            ),
          ),
        if (_currentStep < _steps.length - 1)
          Expanded(
            flex: 2,
            child: ElevatedButton(
              onPressed: () {
                if (_currentStep < _steps.length - 1) {
                  setState(() => _currentStep++);
                  _scrollController.animateTo(
                    0,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOut,
                  );
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: isDark
                    ? Colors.white
                    : const Color(0xFF0C312B),
                foregroundColor: isDark
                    ? Colors.black
                    : const Color(0xFFF4EFE3),
                padding: const EdgeInsets.symmetric(vertical: 18),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'NEXT STEP',
                    style: GoogleFonts.gelasio(
                      fontWeight: FontWeight.w700,
                      fontSize: 10,
                      letterSpacing: 2,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 14,
                    color: Theme.of(context).scaffoldBackgroundColor,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  IconData _getIconData(String? iconName) {
    switch (iconName) {
      case 'Users':
        return LucideIcons.users;
      case 'Target':
        return LucideIcons.target;
      case 'Trophy':
        return LucideIcons.trophy;
      case 'Award':
        return LucideIcons.award;
      case 'ShieldCheck':
        return LucideIcons.shieldCheck;
      case 'Compass':
        return LucideIcons.compass;
      case 'Sparkles':
        return LucideIcons.sparkles;
      case 'Eye':
        return LucideIcons.eye;
      case 'Milestone':
        return LucideIcons.milestone;
      case 'Heart':
        return LucideIcons.heart;
      case 'Briefcase':
        return LucideIcons.briefcase;
      default:
        return LucideIcons.helpCircle;
    }
  }
}
