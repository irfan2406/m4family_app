import 'dart:io';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/presentation/widgets/side_menu_button.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/careers/job_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/careers/job_apply_screen.dart';
import 'package:m4_mobile/presentation/widgets/conditional_drawer.dart';
import 'package:m4_mobile/presentation/widgets/guest_main_shell.dart';
import 'package:go_router/go_router.dart';
import 'package:m4_mobile/presentation/widgets/shell_back.dart';

class CareersScreen extends ConsumerStatefulWidget {
  /// True when this is a tab inside a shell, which already owns the menu.
  /// A nested drawer of our own would open underneath the shell's floating
  /// nav pill instead of over it.
  final bool embedded;

  const CareersScreen({super.key, this.embedded = false});

  @override
  ConsumerState<CareersScreen> createState() => _CareersScreenState();
}

/// The filter chips for [jobs]: ALL, then every department once (in capitals,
/// as the chips show them), in the order the jobs list them.
List<String> careerCategories(List<dynamic> jobs) {
  final categories = <String>['ALL'];
  for (final job in jobs) {
    if (job is! Map) continue;
    final department = (job['department'] ?? '').toString().trim();
    final chip = department.toUpperCase();
    if (chip.isEmpty || categories.contains(chip)) continue;
    categories.add(chip);
  }
  return categories;
}

class _CareersScreenState extends ConsumerState<CareersScreen> {
  List<dynamic> _jobs = [];
  Map<String, dynamic>? _cmsData;
  bool _isLoading = true;
  String _activeCategory = 'ALL';

  /// ALL, then each department the admin's published jobs are in, in the
  /// order the jobs come. It was a fixed list (SALES, HR, MARKETING, PROJECT
  /// MANAGEMENT, OPERATIONS, as on the website), so a Construction job could
  /// only be found under ALL, and HR always showed an empty list.
  List<String> get _categories => careerCategories(_jobs);

  @override
  void initState() {
    super.initState();
    _fetchData();
  }

  Future<void> _fetchData() async {
    try {
      final apiClient = ref.read(apiClientProvider);

      debugPrint("--- START FETCHING CAREERS ---");

      // 1. Jobs
      final jRes = await apiClient.getJobs();
      debugPrint("JOBS STATUS CODE: ${jRes.statusCode}");
      debugPrint("JOBS DATA TYPE: ${jRes.data.runtimeType}");

      if (jRes.data is Map) {
        final Map<String, dynamic> data = Map<String, dynamic>.from(jRes.data);
        if (data['status'] == true || data['status'] == 'true') {
          _jobs = data['data'] ?? [];
          debugPrint("SUCCESS: FETCHED ${_jobs.length} JOBS");
        } else {
          debugPrint(
            "FAILED: JOBS API RETURNED STATUS FALSE: ${data['message']}",
          );
        }
      }

      // 2. CMS
      final cRes = await apiClient.getCmsPage('careers');
      if (cRes.data is Map) {
        final Map<String, dynamic> data = Map<String, dynamic>.from(cRes.data);
        if (data['status'] == true || data['status'] == 'true') {
          _cmsData = data['data'];
          debugPrint("SUCCESS: FETCHED CMS DATA: ${_cmsData?['title']}");
        }
      }

      debugPrint("--- END FETCHING CAREERS ---");
    } catch (e) {
      debugPrint("CAREERS FETCH ERROR: $e");
    }
    if (mounted) setState(() => _isLoading = false);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        centerTitle: true,
        title: Text(
          'CAREERS',
          style: GoogleFonts.inter(
            color: isDark ? Colors.white : const Color(0xFF0C312B),
            fontWeight: FontWeight.w600,
            fontSize: 17,
            letterSpacing: 1.5,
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
                // Working back: pop if pushed, else go home.
                if (Navigator.of(context).canPop()) {
                  Navigator.pop(context);
                } else if (!ShellBackScope.goBack(context)) {
                  // A tab: back to the page it was opened from.
                  ref.read(guestNavigationProvider.notifier).state = 0;
                  context.go('/home');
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
          child: _isLoading
              ? Center(
                  child: CircularProgressIndicator.adaptive(
                    valueColor: AlwaysStoppedAnimation<Color>(
                      isDark ? Colors.white24 : Colors.black12,
                    ),
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 24,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildHero(),
                      const SizedBox(height: 48),
                      _buildCategoryFilter(),
                      const SizedBox(height: 40),
                      _buildJobList(),
                      const SizedBox(height: 120),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildHero() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final title = _cmsData?['title'] ?? 'BUILD YOUR\nLEGACY';
    final content =
        _cmsData?['content'] ??
        'Explore opportunities to join M4 Family. We create spaces that redefine living.';

    // Clean title: Ensure it says "CAREERS AT M4" to match web
    String displayTitle = title.toString().toUpperCase();
    if (!displayTitle.contains('M4')) {
      displayTitle = 'CAREERS AT\nM4';
    }

    // Clean content: Remove the <h1> title if it exists to avoid redundancy
    String displayContent = content.toString();
    if (displayContent.contains('</h1>')) {
      displayContent = displayContent.split('</h1>').last;
    }
    displayContent = displayContent
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    // Web parity: big hero title, then a "Careers" sub-heading, then the
    // description paragraph (matches the reference screenshot's three tiers).
    // Strip a trailing "at M4" so it reads just "Careers" and doesn't repeat
    // the big "CAREERS AT M4" hero above it.
    var subheading = (_cmsData?['title'] ?? 'Careers').toString().trim();
    subheading = subheading
        .replaceAll(RegExp(r'\s*at\s+M4\s*$', caseSensitive: false), '')
        .trim();
    if (subheading.isEmpty) subheading = 'Careers';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Thin heading, plain black (no gradient).
        Text(
          displayTitle,
          style: GoogleFonts.gelasio(
            color: isDark ? Colors.white : const Color(0xFF0C312B),
            fontSize: 34,
            fontWeight: FontWeight.w400,
            letterSpacing: -0.5,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 20),
        Text(
          subheading,
          style: GoogleFonts.gelasio(
            color: isDark ? Colors.white : const Color(0xFF0C312B),
            fontSize: 24,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.5,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          displayContent,
          style: GoogleFonts.inter(
            color: (isDark ? Colors.white : const Color(0xFF0C312B))
                .withOpacity(0.6),
            fontSize: 16,
            fontWeight: FontWeight.w400,
            height: 1.6,
          ),
        ),
      ],
    ).animate().fadeIn().slideY(begin: 0.1);
  }

  Widget _buildCategoryFilter() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _categories.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final cat = _categories[index];
          final isActive = _activeCategory == cat;
          return GestureDetector(
            onTap: () => setState(() => _activeCategory = cat),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              decoration: BoxDecoration(
                color: isActive
                    ? (isDark ? Colors.white : const Color(0xFF0C312B))
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isActive
                      ? Colors.transparent
                      : (isDark ? Colors.white : const Color(0xFF0C312B))
                            .withOpacity(0.1),
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                cat,
                style: GoogleFonts.inter(
                  color: isActive
                      ? (isDark ? const Color(0xFF0C312B) : Colors.white)
                      : (isDark ? Colors.white60 : const Color(0xFF155A4F)),
                  fontSize: 9,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.5,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildJobList() {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    debugPrint("TOTAL JOBS IN LIST: ${_jobs.length}");
    debugPrint("ACTIVE CATEGORY: $_activeCategory");

    final filteredJobs = _jobs.where((j) {
      if (_activeCategory == 'ALL') return true;
      final dept = j['department']?.toString().trim().toUpperCase();
      return dept == _activeCategory;
    }).toList();

    debugPrint("FILTERED JOBS COUNT: ${filteredJobs.length}");

    if (filteredJobs.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 64, horizontal: 32),
        decoration: BoxDecoration(
          // Lighter, whiter "shadow box": soft white card with a faint border
          // and a subtle drop shadow (matches the reference empty state).
          color: isDark
              ? Colors.white.withOpacity(0.03)
              : const Color(0xFFF4EFE3),
          borderRadius: BorderRadius.circular(48),
          border: Border.all(
            color: (isDark ? Colors.white : const Color(0xFF0C312B))
                .withOpacity(0.05),
          ),
          boxShadow: isDark
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.04),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                // Lighter grey logo disc.
                color: (isDark ? Colors.white : const Color(0xFF0C312B))
                    .withOpacity(0.035),
                shape: BoxShape.circle,
              ),
              child: Icon(
                LucideIcons.briefcase,
                color: (isDark ? Colors.white : const Color(0xFF0C312B))
                    .withOpacity(0.12),
                size: 40,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'NO ACTIVE VACANCIES CURRENTLY AVAILABLE',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                color: (isDark ? Colors.white : const Color(0xFF0C312B))
                    .withOpacity(0.72),
                fontSize: 10,
                fontWeight: FontWeight.w600,
                letterSpacing: 2,
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      children: filteredJobs.map((job) => _buildJobCard(job)).toList(),
    );
  }

  Widget _buildJobCard(Map<String, dynamic> job) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => JobDetailScreen(job: job)),
        ),
        borderRadius: BorderRadius.circular(40),
        child: Container(
          padding: const EdgeInsets.all(30),
          decoration: BoxDecoration(
            // Web parity: bigger white card (p-8, rounded-[2.5rem]) + shadow.
            color: isDark
                ? Colors.white.withOpacity(0.04)
                : const Color(0xFFF4EFE3),
            borderRadius: BorderRadius.circular(40),
            border: Border.all(
              color: (isDark ? Colors.white : const Color(0xFF0C312B))
                  .withOpacity(0.05),
            ),
            boxShadow: isDark
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.05),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (job['title'] ?? '').toString().toUpperCase(),
                      style: GoogleFonts.gelasio(
                        color: isDark ? Colors.white : const Color(0xFF0C312B),
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.5,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 16),
                    // Web parity: department • location-pill.
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          (job['department'] ?? '').toString().toUpperCase(),
                          style: GoogleFonts.inter(
                            color: isDark
                                ? Colors.white70
                                : const Color(0xFF0C312B),
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.5,
                          ),
                        ),
                        Container(
                          width: 4,
                          height: 4,
                          decoration: BoxDecoration(
                            color:
                                (isDark
                                        ? Colors.white
                                        : const Color(0xFF0C312B))
                                    .withOpacity(0.2),
                            shape: BoxShape.circle,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color:
                                (isDark
                                        ? Colors.white
                                        : const Color(0xFF0C312B))
                                    .withOpacity(0.03),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color:
                                  (isDark
                                          ? Colors.white
                                          : const Color(0xFF0C312B))
                                      .withOpacity(0.1),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                LucideIcons.mapPin,
                                color:
                                    (isDark
                                            ? Colors.white
                                            : const Color(0xFF0C312B))
                                        .withOpacity(0.4),
                                size: 12,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                (job['location'] ?? 'MUMBAI')
                                    .toString()
                                    .toUpperCase(),
                                style: GoogleFonts.inter(
                                  color:
                                      (isDark
                                              ? Colors.white
                                              : const Color(0xFF0C312B))
                                          .withOpacity(0.68),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w500,
                                  letterSpacing: 1,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  // Web parity: light circle (w-12) with a dark chevron (w-6).
                  color: (isDark ? Colors.white : const Color(0xFF0C312B))
                      .withOpacity(0.05),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  LucideIcons.chevronRight,
                  color: (isDark ? Colors.white : const Color(0xFF0C312B))
                      .withOpacity(0.7),
                  size: 24,
                ),
              ),
            ],
          ),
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
