import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:m4_mobile/core/utils/image_prewarm.dart';

/// The app-wide picture queue: what the home screen shows (banners, first
/// cards) downloads before photos for other tabs — measured on a phone, a
/// 150 KB banner used to wait ~14 s behind every project's multi-MB original.
void main() {
  late List<String> fetched;
  late Map<String, Completer<void>> pending;

  setUp(() {
    resetPrewarmQueue();
    fetched = [];
    pending = {};
    // One download at a time: each one finishes when the test says so.
    prewarmFetch = (url) {
      fetched.add(url);
      return (pending[url] = Completer<void>()).future;
    };
  });

  Future<void> finish(String url) async {
    pending[url]!.complete();
    await pumpEventQueue();
  }

  test('banners download before a background project photo', () async {
    final hold = Completer<void>();
    holdBackgroundPrewarm(hold.future);

    // Projects arrive first (as they often do) …
    prewarmImages(['https://x/cledor-6mb.jpg', 'https://x/skai.jpg']);
    await pumpEventQueue();
    expect(fetched, isEmpty, reason: 'background waits for the home row');

    // … then the home's banners.
    prewarmImages([
      'https://x/banner-1.jpg',
      'https://x/banner-2.jpg',
    ], firstInLine: true);
    hold.complete();
    await pumpEventQueue();
    expect(fetched, ['https://x/banner-1.jpg']);

    await finish('https://x/banner-1.jpg');
    await finish('https://x/banner-2.jpg');
    await finish('https://x/cledor-6mb.jpg');
    await finish('https://x/skai.jpg');
    expect(fetched, [
      'https://x/banner-1.jpg',
      'https://x/banner-2.jpg',
      'https://x/cledor-6mb.jpg',
      'https://x/skai.jpg',
    ]);
  });

  test('one at a time, and nothing is downloaded twice', () async {
    prewarmImages(['https://x/a.jpg', 'https://x/b.jpg', 'https://x/a.jpg']);
    await pumpEventQueue();
    expect(fetched, ['https://x/a.jpg'], reason: 'never two at once');

    prewarmImages(['https://x/a.jpg'], firstInLine: true); // already fetching
    await finish('https://x/a.jpg');
    await finish('https://x/b.jpg');
    expect(fetched, ['https://x/a.jpg', 'https://x/b.jpg']);
  });

  test('a background photo asked for on screen moves up the line', () async {
    final hold = Completer<void>();
    holdBackgroundPrewarm(hold.future);
    prewarmImages(['https://x/p1.jpg', 'https://x/p2.jpg', 'https://x/p3.jpg']);
    prewarmImages(['https://x/p3.jpg'], firstInLine: true);
    hold.complete();
    await pumpEventQueue();
    expect(fetched, ['https://x/p3.jpg']);
    await finish('https://x/p3.jpg');
    await finish('https://x/p1.jpg');
    await finish('https://x/p2.jpg');
    expect(fetched, ['https://x/p3.jpg', 'https://x/p1.jpg', 'https://x/p2.jpg']);
  });

  test('a failed download may be asked for again later', () async {
    prewarmFetch = (url) {
      fetched.add(url);
      return Future<void>.error(Exception('offline'));
    };
    prewarmImages(['https://x/a.jpg']);
    await pumpEventQueue();
    prewarmImages(['https://x/a.jpg']);
    await pumpEventQueue();
    expect(fetched, ['https://x/a.jpg', 'https://x/a.jpg']);
  });

  test('the hold never blocks forever', () async {
    holdBackgroundPrewarm(
      Completer<void>().future, // never completes
      max: const Duration(milliseconds: 50),
    );
    prewarmImages(['https://x/a.jpg']);
    await pumpEventQueue();
    expect(fetched, isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await pumpEventQueue();
    expect(fetched, ['https://x/a.jpg']);
  });
}
