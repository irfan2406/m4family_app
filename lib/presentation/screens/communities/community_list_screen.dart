import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:m4_mobile/presentation/widgets/image_loading_shimmer.dart';
import 'package:m4_mobile/core/utils/image_variants.dart';
import 'package:m4_mobile/presentation/widgets/blur_placeholder.dart';
import 'package:m4_mobile/presentation/widgets/conditional_drawer.dart';
import 'package:m4_mobile/presentation/widgets/menu_navigation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m4_mobile/presentation/providers/live_sync_provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/presentation/widgets/side_menu_button.dart';
import 'dart:convert';
import 'dart:ui';
import 'package:m4_mobile/presentation/widgets/main_shell.dart';
import 'package:m4_mobile/presentation/providers/communities_provider.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/cp_shell_provider.dart';
import 'package:m4_mobile/presentation/widgets/cp_bottom_nav.dart';
import 'package:m4_mobile/presentation/screens/communities/community_detail_screen.dart';
import 'package:m4_mobile/presentation/widgets/home_image_card.dart';
import 'package:m4_mobile/presentation/widgets/status_bar_cover.dart';
import 'package:m4_mobile/presentation/widgets/status_bar_icons.dart';
import 'package:m4_mobile/presentation/widgets/shell_back.dart';

class CommunityListScreen extends ConsumerStatefulWidget {
  const CommunityListScreen({super.key});

  @override
  ConsumerState<CommunityListScreen> createState() =>
      _CommunityListScreenState();
}

class _CommunityListScreenState extends ConsumerState<CommunityListScreen> {
  bool _isExpanded = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref.read(communitiesProvider.notifier).fetchCommunities(),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Admin edits: reload in place when the server reports a change.
    listenForAdminChanges(
      ref,
      const {SyncTopic.communities},
      () =>
          ref.read(communitiesProvider.notifier).fetchCommunities(silent: true),
    );
    final state = ref.watch(communitiesProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Partner-menu screens show the CP bottom nav (pushed over the shell, so
    // a tab tap pops back and selects that shell tab). Only for CP role.
    final role = (ref.watch(authProvider).user?['role'] ?? '')
        .toString()
        .toLowerCase();
    final isCp = role == 'cp';
    return StatusBarIcons(
      background: Theme.of(context).scaffoldBackgroundColor,
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        // As the customer Communities tab, the main screen's menu opens
        // (full height, over the bottom bar).
        drawer: menuUnlessTab(context, const ConditionalDrawer()),
        extendBody: true,
        bottomNavigationBar: isCp
            ? CpBottomNav(
                currentIndex: -1,
                onTap: (i) {
                  ref.read(cpNavigationIndexProvider.notifier).state = i;
                  if (Navigator.canPop(context)) Navigator.pop(context);
                },
              )
            : null,
        // The list scrolls up under the phone's status bar: keep its text
        // from showing behind the time and battery icons.
        body: StatusBarCover(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: CustomScrollView(
            slivers: [
              // 🔝 Header — web parity: back button + "M4 FAMILY / DEVELOPMENTS"
              // on the LEFT, dark "..." pill on the RIGHT.
              SliverToBoxAdapter(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(40, 60, 40, 20),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Row(
                          children: [
                            GestureDetector(
                              onTap: () {
                                if (Navigator.canPop(context)) {
                                  Navigator.pop(context);
                                } else if (!ShellBackScope.goBack(context)) {
                                  // A tab: back to where it was opened from.
                                  ref.read(navigationProvider.notifier).state =
                                      0;
                                }
                              },
                              child: Container(
                                width: 45,
                                height: 45,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color:
                                      (isDark
                                              ? Colors.white
                                              : const Color(0xFF0C312B))
                                          .withOpacity(0.05),
                                  border: Border.all(
                                    color:
                                        (isDark
                                                ? Colors.white
                                                : const Color(0xFF0C312B))
                                            .withOpacity(0.1),
                                  ),
                                ),
                                child: Icon(
                                  LucideIcons.chevronLeft,
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF0C312B),
                                  size: 20,
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  // Web parity: the page header is a single
                                  // "COMMUNITIES" — it used to read
                                  // "M4 FAMILY / DEVELOPMENTS".
                                  'COMMUNITIES',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    color: isDark
                                        ? Colors.white
                                        : const Color(0xFF155A4F),
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: -0.3,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SideMenuButton(),
                    ],
                  ),
                ),
              ),

              // 🏗️ Intro Section
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 40,
                    vertical: 20,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'ABOUT THE COMMUNITIES',
                        // Two lines, as the web wraps it. Pinned to one line the
                        // word COMMUNITIES was simply clipped off the heading.
                        maxLines: 2,
                        overflow: TextOverflow.visible,
                        style: GoogleFonts.gelasio(
                          // Web parity: thin elegant serif on one line (not heavy bold).
                          fontSize: 26,
                          fontWeight: FontWeight.w400,
                          color: isDark
                              ? Colors.white
                              : const Color(0xFF0C312B),
                          letterSpacing: -0.5,
                          height: 1.1,
                        ),
                      ),
                      const SizedBox(height: 30),
                      AnimatedCrossFade(
                        duration: const Duration(milliseconds: 300),
                        crossFadeState: _isExpanded
                            ? CrossFadeState.showSecond
                            : CrossFadeState.showFirst,
                        firstChild: Text(
                          'At M4 Family Developments, we are dedicated to delivering a luxury experience that goes beyond the ordinary. Our commitment to exquisite living, unparalleled quality, and iconic design is evident in ...',
                          // Web parity: description is sans-serif (font-sans),
                          // muted, text-[13px] font-medium (not serif).
                          style: GoogleFonts.inter(
                            color:
                                (isDark
                                        ? Colors.white
                                        : const Color(0xFF0C312B))
                                    .withOpacity(0.78),
                            fontSize: 14.5,
                            height: 1.6,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        secondChild: Text(
                          'At M4 Family Developments, we are dedicated to delivering a luxury experience that goes beyond the ordinary. Our commitment to exquisite living, unparalleled quality, and iconic design is evident in every community we curate. We believe in creating spaces that faster connection, inspiration, and a sense of belonging for every resident. Our developments are strategically located to offer the best of urban living with a touch of serenity.',
                          // Web parity: description is sans-serif (font-sans),
                          // muted, text-[13px] font-medium (not serif).
                          style: GoogleFonts.inter(
                            color:
                                (isDark
                                        ? Colors.white
                                        : const Color(0xFF0C312B))
                                    .withOpacity(0.78),
                            fontSize: 14.5,
                            height: 1.6,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      GestureDetector(
                        onTap: () => setState(() => _isExpanded = !_isExpanded),
                        child: Container(
                          padding: const EdgeInsets.only(bottom: 2),
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(
                                color:
                                    (isDark
                                            ? Colors.white
                                            : const Color(0xFF0C312B))
                                        .withOpacity(0.3),
                                width: 1,
                              ),
                            ),
                          ),
                          child: Text(
                            _isExpanded ? 'Read less' : 'Read more',
                            style: GoogleFonts.inter(
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF155A4F),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // 🏗️ Grid of Communities
              if (state.isLoading)
                SliverToBoxAdapter(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(100.0),
                      child: CircularProgressIndicator.adaptive(
                        valueColor: AlwaysStoppedAnimation<Color>(
                          isDark ? Colors.white : const Color(0xFF0C312B),
                        ),
                      ),
                    ),
                  ),
                )
              else if (state.error != null)
                SliverToBoxAdapter(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(40.0),
                      child: Text(
                        state.error!,
                        style: TextStyle(
                          color: isDark
                              ? Colors.white38
                              : const Color(0xFF155A4F),
                        ),
                      ),
                    ),
                  ),
                )
              else if (state.communities.isEmpty)
                // Web parity: an empty catalog shows a bordered card rather than
                // ending the page after "Read more".
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(40, 20, 40, 100),
                  sliver: SliverToBoxAdapter(
                    child: Container(
                      height: 170,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color:
                              (isDark ? Colors.white : const Color(0xFF0C312B))
                                  .withValues(alpha: 0.15),
                        ),
                      ),
                      child: Text(
                        'NO ACTIVE COMMUNITIES FOUND',
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.5,
                          color:
                              (isDark ? Colors.white : const Color(0xFF0C312B))
                                  .withValues(alpha: 0.55),
                        ),
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(40, 20, 40, 100),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate((context, index) {
                      final community = state.communities[index];
                      return _CommunityCard(community: community);
                    }, childCount: state.communities.length),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// Web parity: an empty/broken community image shows a light neutral area
// (like the web card), not a solid black block.
Widget _communityImagePlaceholder() => Container(
  decoration: const BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xFFC5A35B), Color(0xFFC5A35B)],
    ),
  ),
  child: Center(
    child: Icon(
      LucideIcons.building2,
      color: const Color(0xFF0C312B).withOpacity(0.15),
      size: 40,
    ),
  ),
);

/// Renders a community image. Backend images can be base64 `data:` URIs,
/// which CachedNetworkImage cannot decode (it only fetches over http) — those
/// must go through Image.memory, or the card falls back to a black
/// building-icon placeholder (the bug this fixes).
Widget _communityImage(String url, {BoxFit fit = BoxFit.cover}) {
  if (url.startsWith('data:')) {
    try {
      final base64Str = url.substring(url.indexOf(',') + 1);
      return Image.memory(
        base64Decode(base64Str),
        fit: fit,
        cacheWidth: 1080,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (_, __, ___) => _communityImagePlaceholder(),
      );
    } catch (_) {
      return _communityImagePlaceholder();
    }
  }
  if (url.isEmpty) return _communityImagePlaceholder();
  return CachedNetworkImage(
    fadeInDuration: Duration.zero,
    fadeOutDuration: Duration.zero,
    memCacheWidth: 1080,
    // The backend's card-size copy when it has one (see image_variants.dart).
    imageUrl: sizedImageUrl(url, ImageSize.card),
    fit: fit,
    placeholder: (context, u) =>
        blurPlaceholder(url, fit: fit, orElse: const ImageLoadingShimmer()),
    errorWidget: (context, u, e) => _communityImagePlaceholder(),
  );
}

class _CommunityCard extends ConsumerWidget {
  final dynamic community;
  const _CommunityCard({required this.community});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final apiClient = ref.watch(apiClientProvider);
    final imageUrl = apiClient.resolveUrl(
      community['image'] ?? community['imageUrl'],
    );

    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => CommunityDetailScreen(community: community),
        ),
      ),
      // The clean picture with the name and arrow on a panel beneath it —
      // the app's one image card.
      child: HomeImageCard(
        width: null,
        margin: const EdgeInsets.only(bottom: 20),
        image: (fit) => _communityImage(imageUrl, fit: fit),
        title: community['title']?.toString() ?? 'COMMUNITY',
        // Softer cream strip on the Communities list (per request); every
        // other card keeps the default 0.8.
        panelOpacity: 0.6,
      ),
    );
  }
}
