import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m4_mobile/core/utils/image_prewarm.dart';
import 'package:m4_mobile/core/utils/image_variants.dart';
import 'package:m4_mobile/core/utils/media_url.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/communities_provider.dart';
import 'package:m4_mobile/presentation/providers/hero_slider_provider.dart';
import 'package:m4_mobile/presentation/providers/live_sync_provider.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';

/// Starts downloading every project's card photo as soon as the app opens.
///
/// The backend's full-size originals (1.5–6 MB each) took 5–15 s to arrive on
/// a phone; the small copies it now sends next to them (see
/// image_variants.dart) are what is warmed here. Until a picture arrives its
/// card shows its loading placeholder. The
/// home screens already warm their first few cards, but only once their own
/// data is in, and the Properties list warmed nothing. Here the shared
/// catalog is read at start-up and each project's Master Image (`heroImage`,
/// the picture every project card shows) goes into the shared disk cache —
/// so by the time Properties or a home tab is opened, the photos are usually
/// already on the phone and appear at once.
///
/// Downloads run one at a time (see [prewarmImages]) and a URL already being
/// fetched by a screen is shared, not downloaded twice. When the admin edits
/// projects (live sync) the new photos are warmed too.
///
/// Order matters: what the home screen shows comes first — the hero banners
/// in slide order, then the community cards (the home row's default tab) —
/// and the project photos (for the Properties tab) only after those are
/// queued. Measured on a phone with an empty cache, the first banner (150 KB)
/// used to appear ~14 s after the home page because it shared the line with
/// every project's multi-MB original.
class PhotoPrewarmScope extends ConsumerStatefulWidget {
  const PhotoPrewarmScope({super.key, required this.child});

  final Widget child;

  /// Enough for every card a person is likely to scroll to.
  static const int maxProjects = 12;

  @override
  ConsumerState<PhotoPrewarmScope> createState() => _PhotoPrewarmScopeState();
}

class _PhotoPrewarmScopeState extends ConsumerState<PhotoPrewarmScope> {
  /// URLs already queued this session, so a catalog refresh only adds new ones.
  final Set<String> _queued = {};

  /// Home pictures this many deep in each list are warmed first in line.
  static const int _homeRowDepth = 3;

  @override
  void initState() {
    super.initState();
    // Project photos wait until the home's own pictures are in line.
    final homeQueued = Completer<void>();
    holdBackgroundPrewarm(homeQueued.future);
    // After the first frame, so start-up itself is never delayed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final banners = ref
          .read(heroSliderProvider.future)
          .then(_warmBanners, onError: (_) {});
      final communities = _communitiesLoaded().then(_warmCommunities);
      Future.wait([banners, communities]).whenComplete(() {
        if (!homeQueued.isCompleted) homeQueued.complete();
      });
      ref.read(projectsProvider.future).then(_warm, onError: (_) {});
    });
  }

  // Each picture is warmed in the size its screen draws it at (see
  // image_variants.dart): the banners' 1920 px copy, the cards' 1000 px one.
  void _warmBanners(List<HeroSlide> slides) {
    if (!mounted) return;
    prewarmImages(
      slides.map((s) => sizedImageUrl(s.url, ImageSize.large)),
      firstInLine: true,
    );
  }

  void _warmCommunities(List<dynamic> communities) {
    if (!mounted) return;
    final api = ref.read(apiClientProvider);
    prewarmImages([
      for (final c in communities.take(_homeRowDepth))
        if (c is Map)
          sizedImageUrl(
            api.resolveUrl(mediaUrlOf(c['image'])),
            ImageSize.card,
          ),
    ], firstInLine: true);
  }

  /// The communities list once its first load has finished (empty on error).
  Future<List<dynamic>> _communitiesLoaded() {
    final done = Completer<List<dynamic>>();
    late final ProviderSubscription<CommunitiesState> sub;
    sub = ref.listenManual<CommunitiesState>(communitiesProvider, (_, next) {
      if (!next.isLoading && !done.isCompleted) {
        done.complete(next.communities);
      }
    }, fireImmediately: true);
    return done.future.whenComplete(() => sub.close());
  }

  void _warm(List<dynamic> projects) {
    if (!mounted) return;
    final api = ref.read(apiClientProvider);
    final urls = <String>[];
    for (final p in projects.take(PhotoPrewarmScope.maxProjects)) {
      final hero = projectHeroUrl(p);
      if (hero.isEmpty) continue;
      final url = sizedImageUrl(api.resolveUrl(hero), ImageSize.card);
      if (url.startsWith('http') && _queued.add(url)) urls.add(url);
    }
    prewarmImages(urls);
  }

  @override
  Widget build(BuildContext context) {
    // A fresh catalog (first load, or an admin edit) may carry new photos.
    ref.listen<AsyncValue<List<dynamic>>>(projectsProvider, (_, next) {
      final projects = next.valueOrNull;
      if (projects != null) _warm(projects);
    });
    listenForAdminChanges(ref, const {SyncTopic.catalog}, () {
      ref.read(projectsProvider.future).then(_warm, onError: (_) {});
    });
    return widget.child;
  }
}
