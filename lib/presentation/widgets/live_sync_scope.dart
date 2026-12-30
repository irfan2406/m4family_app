import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m4_mobile/core/utils/support_handlers.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/custom_views_provider.dart';
import 'package:m4_mobile/presentation/providers/hero_slider_provider.dart';
import 'package:m4_mobile/presentation/providers/image_overlay_provider.dart';
import 'package:m4_mobile/presentation/providers/live_sync_provider.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';

/// Keeps admin-managed data in step with the server while the app is open.
///
/// On launch, whenever the app returns to the foreground, and every
/// [checkInterval] while it stays open, it asks the server whether projects,
/// site config, content, communities or amenities changed. The checks are cheap:
/// projects, config, content and amenities are revalidated with their ETag, so an
/// unchanged topic costs an empty `304 Not Modified`. Communities are compared by each
/// community's `updatedAt` instead, because their payload carries a
/// `projectCount` that differs on every request (a backend bug), which makes
/// their ETag useless as a change signal.
///
/// Project detail endpoints are deliberately never polled: each request bumps
/// the project's `views` counter (so its ETag is new every time), and an open
/// page re-checking it would inflate views. Pages watch [SyncTopic.amenities]
/// for their amenity icons instead.
///
/// When a topic changed, the shared providers are refreshed and a
/// [LiveSyncEvent] is published; open screens that call [listenForAdminChanges]
/// reload in place. The first round only records the baseline.
///
/// A topic whose check failed (no internet, server down) is also refreshed once
/// when the server answers again: whatever loaded in between may be empty or
/// old, and an unchanged ETag would never say so.
///
/// While someone is signed in, each round also reads `GET /api/sync/version`
/// (with the sign-in token), whose `bookings` and `documents` times change
/// when the admin edits that person's flats or their documents; My Properties
/// listens for [SyncTopic.bookings] and [SyncTopic.documents]. The server's
/// silent SYNC push ([syncPushProvider]) starts a round at once; a push can be
/// late or missed, so the rounds go on as well.
///
/// Nothing is checked while the app is in the background (battery); coming
/// back checks at once.
class LiveSyncScope extends ConsumerStatefulWidget {
  const LiveSyncScope({super.key, required this.child});

  final Widget child;

  // 10s: a round is 5 small requests, almost all empty 304s, plus one tiny
  // `/api/sync/version` read while signed in. Much shorter
  // keeps the phone's radio awake (battery) and loads the API for little gain;
  // instant updates are meant to come from server push, not a faster poll.
  static const Duration checkInterval = Duration(seconds: 10);

  @override
  ConsumerState<LiveSyncScope> createState() => _LiveSyncScopeState();
}

class _LiveSyncScopeState extends ConsumerState<LiveSyncScope>
    with WidgetsBindingObserver {
  static const Map<SyncTopic, String> _paths = {
    SyncTopic.catalog: '/api/catalog/projects',
    SyncTopic.config: '/api/config',
    SyncTopic.content: '/api/content',
    SyncTopic.communities: '/api/catalog/communities',
    SyncTopic.amenities: '/api/catalog/amenities',
  };

  /// Last ETag (for communities, the fingerprint) seen per topic.
  final Map<SyncTopic, String> _marks = {};

  /// Topics whose last check got no usable answer.
  final Set<SyncTopic> _missed = {};
  Timer? _timer;
  bool _checking = false;

  /// Last-change times of the signed-in person's own topics, from
  /// `/api/sync/version`, and whose they are ([_personalOwner]). The first
  /// answer for a person only records them.
  final Map<SyncTopic, String> _personalMarks = {};
  String? _personalOwner;

  /// The ETag of that answer: sent back, an unchanged one is an empty 304.
  String? _personalEtag;

  static final Set<SyncTopic> _personalTopics = {
    for (final t in SyncTopic.values)
      if (t.isPersonal) t,
  };

  /// Personal topics a SYNC push named, for the next round to publish.
  final Set<SyncTopic> _pushed = {};

  /// A push came during a round, which then runs once more.
  bool _again = false;

  /// Lets the WhatsApp and Call buttons read the admin's numbers when tapped.
  Future<Object?> _readConfig() async =>
      (await ref.read(apiClientProvider).getPublicConfig()).data;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SupportHandlers.readAdminConfig = _readConfig;
    ref.listenManual<LiveSyncEvent>(syncPushProvider, (previous, next) {
      if (next.topics.isNotEmpty) _onPush(next.topics);
    });
    _startTimer();
    // Record the baseline once the first frame is up.
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (SupportHandlers.readAdminConfig == _readConfig) {
      SupportHandlers.readAdminConfig = null;
    }
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _check();
      _startTimer();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      // No polling while the app is in the background.
      _timer?.cancel();
      _timer = null;
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(LiveSyncScope.checkInterval, (_) => _check());
  }

  /// In the background no checks run (battery). A push that arrives there is
  /// kept for the check made when the app comes back.
  bool get _inBackground {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached;
  }

  Future<void> _check() async {
    if (_checking || !mounted || _inBackground) return;
    _checking = true;
    try {
      do {
        _again = false;
        final pushed = Set.of(_pushed);
        _pushed.clear();
        final changed = <SyncTopic>{};
        for (final topic in _paths.keys) {
          if (await _changed(topic)) changed.add(topic);
        }
        changed.addAll(await _personalChanges());
        // The server's push says these changed, even if its times don't
        // show it yet.
        changed.addAll(pushed);
        if (changed.isNotEmpty && mounted) _publish(changed);
      } while (_again && mounted);
    } finally {
      _checking = false;
    }
  }

  /// A silent SYNC push: check now. Its personal topics are published even
  /// when `/api/sync/version` can't be read.
  void _onPush(Set<SyncTopic> topics) {
    if (ref.read(authProvider).status == AuthStatus.authenticated) {
      _pushed.addAll(topics.where((t) => t.isPersonal));
    }
    if (_checking) {
      _again = true;
    } else {
      _check();
    }
  }

  void _forgetPersonal() {
    _personalMarks.clear();
    _personalOwner = null;
    _personalEtag = null;
  }

  /// The signed-in person's own topics that changed since the last round,
  /// from `GET /api/sync/version`, sent with the sign-in token and the last
  /// ETag. Nothing when signed out or when it can't be read; a 401 here never
  /// signs anyone out. The backend's rules (29 Dec 2026):
  /// * an expired or invalid token still gets a 200, without the personal
  ///   times: no `bookings` means "not signed in", never a change;
  /// * a 503 (SYNC_UNAVAILABLE) means the times can't be read: the open
  ///   pages load their lists directly instead.
  Future<Set<SyncTopic>> _personalChanges() async {
    final auth = ref.read(authProvider);
    if (auth.status != AuthStatus.authenticated) {
      _forgetPersonal();
      return const {};
    }
    final owner = '${auth.role}:${auth.user?['_id'] ?? auth.user?['id'] ?? ''}';
    if (owner != _personalOwner) {
      _forgetPersonal();
      _personalOwner = owner;
    }
    try {
      final etag = _personalEtag;
      final res = await ref
          .read(apiClientProvider)
          .dio
          .get<dynamic>(
            '/api/sync/version',
            options: Options(
              headers: {if (etag != null) 'If-None-Match': etag},
              receiveTimeout: const Duration(seconds: 20),
              // 304: nothing changed. 503: the times can't be read now.
              validateStatus: (s) => s != null && (s < 500 || s == 503),
            ),
          );
      if (res.statusCode == 304) return const {};
      if (res.statusCode == 503) return _personalTopics;
      final body = res.data;
      final data = res.statusCode == 200 && body is Map ? body['data'] : null;
      if (data is! Map || !data.containsKey('bookings')) return const {};
      final changed = <SyncTopic>{};
      for (final topic in _personalTopics) {
        // Empty until the person has any: a first one is a change too.
        final mark = (data[topic.name] ?? '').toString();
        final before = _personalMarks[topic];
        _personalMarks[topic] = mark;
        if (before != null && before != mark) changed.add(topic);
      }
      _personalEtag = res.headers.value('etag');
      return changed;
    } catch (_) {
      return const {};
    }
  }

  /// Whether [topic] needs a refresh: it changed since the last check, or the
  /// server is answering again after a failed one. Never throws: being offline
  /// or a failed request just means "no news" for now.
  Future<bool> _changed(SyncTopic topic) async {
    final previous = _marks[topic];
    final useEtag = topic != SyncTopic.communities;
    try {
      final res = await ref
          .read(apiClientProvider)
          .dio
          .get<dynamic>(
            _paths[topic]!,
            options: Options(
              headers: {
                if (useEtag && previous != null) 'If-None-Match': previous,
              },
              receiveTimeout: const Duration(seconds: 20),
              // 304 Not Modified is the normal "nothing changed" answer.
              validateStatus: (s) => s != null && s < 500,
            ),
          );
      if (res.statusCode != 200 && res.statusCode != 304) {
        _missed.add(topic);
        return false;
      }
      // The catalog's own download can fail while this small check succeeds.
      final recovered =
          _missed.remove(topic) ||
          (topic == SyncTopic.catalog && catalogFetchFailed);
      if (res.statusCode == 304) return recovered;
      final mark = useEtag
          ? res.headers.value('etag')
          : _communitiesFingerprint(res.data);
      if (mark == null) return recovered;
      _marks[topic] = mark;
      return recovered || (previous != null && previous != mark);
    } catch (_) {
      _missed.add(topic);
      return false;
    }
  }

  /// `_id:updatedAt` of every community, sorted. Ignores `projectCount`, which
  /// the server currently returns differently on each request.
  static String? _communitiesFingerprint(dynamic body) {
    final list = body is Map ? body['data'] : null;
    if (list is! List) return null;
    final parts = [
      for (final c in list)
        if (c is Map) '${c['_id']}:${c['updatedAt']}',
    ]..sort();
    return parts.join('|');
  }

  void _publish(Set<SyncTopic> changed) {
    if (changed.contains(SyncTopic.catalog)) {
      // Drop the memoised catalog first, or the refresh could be handed the
      // copy fetched just before the change.
      forgetCatalogMemo();
      ref.invalidate(projectsProvider);
      // REFINE SEARCH choices and each property's flats.
      ref.invalidate(projectFiltersProvider);
    }
    if (changed.contains(SyncTopic.config)) {
      SupportHandlers.forgetAdminContacts();
      ref.invalidate(heroSliderProvider);
      ref.invalidate(imageOverlayProvider);
      ref.invalidate(customizationPageProvider);
    }
    final current = ref.read(liveSyncProvider);
    ref.read(liveSyncProvider.notifier).state = LiveSyncEvent(
      current.version + 1,
      changed,
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
