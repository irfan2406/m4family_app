import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The kinds of admin-managed data the app keeps in step with the server.
/// [LiveSyncScope] checks each one and reports which of them changed.
enum SyncTopic {
  /// Projects: `/api/catalog/projects` (lists, home cards, project pages).
  catalog,

  /// Site config: `/api/config` (home hero slider and other settings).
  config,

  /// Blog, media, events and highlights: `/api/content`.
  content,

  /// Communities: `/api/catalog/communities`.
  communities,

  /// Amenities and their icons: `/api/catalog/amenities`. The projects list
  /// carries amenities only as ids, so an icon replaced in admin changes this
  /// list and not [catalog]; project pages watch both.
  amenities,

  /// The signed-in person's own bookings (My Properties). Personal, like
  /// [documents]: read from `GET /api/sync/version` with the sign-in token, or
  /// named by the server's silent SYNC push.
  bookings,

  /// Documents the admin added to the person's flats (My Properties cards).
  documents;

  /// Only the signed-in person's own data, checked only while signed in.
  bool get isPersonal => this == bookings || this == documents;
}

/// The topics named by a silent SYNC push. The server sends them as text
/// separated by commas (`"bookings,documents"`), because push values must be
/// text. Names the app doesn't follow are skipped.
Set<SyncTopic> syncTopicsFromPush(Object? raw) {
  final names = raw is List
      ? raw.map((e) => '$e')
      : (raw ?? '').toString().split(',');
  return {
    for (final name in names)
      for (final topic in SyncTopic.values)
        if (topic.name == name.trim().toLowerCase()) topic,
  };
}

/// The topics of a silent SYNC push that concern the signed-in [user]. A push
/// with a `userId` is about that one person's own data: for anyone else its
/// personal topics are dropped, the public ones kept (backend, 29 Dec 2026).
/// When the signed-in account's id is unknown nothing is dropped; the regular
/// check would catch a change anyway.
Set<SyncTopic> syncTopicsForUser(
  Map<String, dynamic> data,
  Map<String, dynamic>? user,
) {
  final topics = syncTopicsFromPush(data['topics']);
  final pushedFor = (data['userId'] ?? '').toString().trim();
  if (pushedFor.isEmpty || user == null) return topics;
  final mine = {
    for (final key in const ['_id', 'id', 'userId'])
      if ((user[key] ?? '').toString().trim().isNotEmpty)
        user[key].toString().trim(),
  };
  if (mine.isEmpty || mine.contains(pushedFor)) return topics;
  return {
    for (final t in topics)
      if (!t.isPersonal) t,
  };
}

/// The latest silent SYNC push (`{type: "SYNC", topics: "…"}`), set by the
/// push handler; [LiveSyncScope] then checks at once instead of waiting for
/// its next round. [LiveSyncEvent.version] tells two pushes apart.
final syncPushProvider = StateProvider<LiveSyncEvent>(
  (ref) => const LiveSyncEvent(0, <SyncTopic>{}),
);

/// One round of "the server says these topics changed". [version] goes up by
/// one per round, so every round is a new value even when the same topic
/// changes twice in a row.
@immutable
class LiveSyncEvent {
  const LiveSyncEvent(this.version, this.topics);

  final int version;
  final Set<SyncTopic> topics;

  bool touches(Set<SyncTopic> watched) => topics.any(watched.contains);
}

/// The latest admin-change round, published by [LiveSyncScope].
final liveSyncProvider = StateProvider<LiveSyncEvent>(
  (ref) => const LiveSyncEvent(0, <SyncTopic>{}),
);

/// Re-runs [reload] whenever the server reports a change in any of [topics],
/// so a screen that is already open shows an admin edit without being reopened.
///
/// Call it from `build` (like any `ref.listen`). [reload] should refresh the
/// screen in place, without showing a loading spinner over its current content.
void listenForAdminChanges(
  WidgetRef ref,
  Set<SyncTopic> topics,
  VoidCallback reload,
) {
  ref.listen<LiveSyncEvent>(liveSyncProvider, (previous, next) {
    if (next.touches(topics)) reload();
  });
}
