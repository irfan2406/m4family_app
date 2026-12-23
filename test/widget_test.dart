// The app starts.
//
// This used to be Flutter's starter "counter" test, which never matched this
// app (there is no counter, and it built the app without its ProviderScope).
// It now checks the real thing: the whole app builds, signed out, on canned
// server data, gets past the launch screens to the guest home, and nothing
// throws on the way.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:m4_mobile/main.dart';

import 'support/fake_webview_platform.dart';
import 'sweep/sweep_support.dart';

void main() {
  testWidgets('the app starts and opens the guest home', (tester) async {
    await runIgnoringFontFetch(() async {
      GoogleFonts.config.allowRuntimeFetching = false;
      await tester.runAsync(loadSweepFonts);
      installFakeWebViewPlatform();
      mockSweepPlugins();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(411, 914);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: sweepOverrides(null),
          child: const M4FamilyApp(),
        ),
      );
      // The home loads its lists first (spinner and "M4 FAMILY").
      for (
        var i = 0;
        i < 60 && find.text('COMMUNITIES').evaluate().isEmpty;
        i++
      ) {
        await sweepFrames(tester, 1);
      }

      expect(tester.takeException(), isNull);
      // The guest home's lists.
      expect(find.text('COMMUNITIES'), findsWidgets);
      expect(find.text('PROPERTIES'), findsWidgets);

      // Let the page's timers run out before the test ends.
      await tester.pumpWidget(const SizedBox());
      await sweepFrames(tester, 30);
    });
  });
}
