import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// Warms the shared image disk cache for the given [urls] in the background.
///
/// The backend serves multi-MB original photos, so the download is the slow
/// part of showing a card — not the decode. [CachedNetworkImage] uses
/// [DefaultCacheManager], so fetching the same URLs here means a card finds its
/// file already on disk and paints immediately when scrolled into view.
///
/// Every caller feeds ONE app-wide queue that downloads one file at a time:
/// several parallel multi-MB downloads starve each other — and the image the
/// user is actually looking at. [firstInLine] pictures (what the home screen
/// shows right now: hero banners, the first row of cards) go before every
/// background one (photos for other tabs), so a 6 MB project photo for the
/// Properties tab can no longer hold up a 150 KB banner on screen. A URL
/// already waiting in the background is moved up when it is asked for first in
/// line; one already downloaded or downloading is not fetched again.
///
/// Only http(s) URLs are fetched — bundled assets and inline `data:` URIs load
/// locally and are skipped. Failures are swallowed (and the URL may be asked
/// for again later); each card still shows its own placeholder/error state if
/// its image never arrives.
void prewarmImages(Iterable<String> urls, {bool firstInLine = false}) {
  for (final url in urls) {
    if (!url.startsWith('http') || _done.contains(url)) continue;
    if (firstInLine) {
      if (_first.contains(url)) continue;
      _later.remove(url);
      _first.add(url);
    } else if (!_first.contains(url) && !_later.contains(url)) {
      _later.add(url);
    }
  }
  _pump();
}

/// Holds background prewarms (not [prewarmImages]' firstInLine ones) until
/// [until] completes — at most [max] — so a multi-MB photo for another tab
/// cannot start downloading before the home screen's own pictures are queued.
/// (Once a file is downloading it runs to the end; this keeps a big one from
/// being first.)
void holdBackgroundPrewarm(
  Future<void> until, {
  Duration max = const Duration(seconds: 6),
}) {
  _backgroundReady = until
      .timeout(max, onTimeout: () {})
      .catchError((Object _) {});
}

/// The download itself; swapped out by tests.
@visibleForTesting
Future<void> Function(String url) prewarmFetch = (url) =>
    DefaultCacheManager().getSingleFile(url);

/// Clears the queue's memory (tests only).
@visibleForTesting
void resetPrewarmQueue() {
  _first.clear();
  _later.clear();
  _done.clear();
  _backgroundReady = Future.value();
}

final _first = <String>{}; // insertion-ordered (LinkedHashSet)
final _later = <String>{};
final _done = <String>{};
Future<void> _backgroundReady = Future.value();
bool _running = false;

void _pump() {
  if (_running) return;
  _running = true;
  unawaited(() async {
    try {
      while (_first.isNotEmpty || _later.isNotEmpty) {
        if (_first.isEmpty) {
          await _backgroundReady;
          // Something for the screen may have arrived while waiting.
          if (_first.isEmpty && _later.isEmpty) break;
        }
        final queue = _first.isNotEmpty ? _first : _later;
        final url = queue.first;
        queue.remove(url);
        _done.add(url);
        try {
          await prewarmFetch(url);
        } catch (_) {
          // Best-effort prewarm; never surface to the UI. Let a later
          // request try this URL again.
          _done.remove(url);
        }
      }
    } finally {
      _running = false;
    }
  }());
}
