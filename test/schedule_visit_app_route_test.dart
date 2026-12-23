// The app's own router (main.dart) for Schedule Visit and the removed
// booking pages.
//
// Partner: `/support/schedule-visit` opens the Book Visit form
// (`/cp/booking/schedule-visit`, POST /api/cp/visits), never the customer
// form that saved a lead with source "online". Customer / investor stay on
// the Schedule Visit form. The six unused investor booking pages
// (`/investor/booking/start` … `/confirmation`) are gone; My Properties at
// `/investor/booking/my-bookings` stays. The four unused partner booking pages
// (`/cp/booking/start`, `/payment-plan`, `/token-payment`, `/confirmation`)
// are gone too; the partner pages the app links to still open.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:m4_mobile/main.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_inquiry_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_my_bookings_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_site_visit_screen.dart';
import 'package:m4_mobile/presentation/screens/profile/my_property_screen.dart';
import 'package:m4_mobile/presentation/screens/support/schedule_visit_screen.dart';

import 'support/fake_webview_platform.dart';
import 'sweep/sweep_support.dart';

void main() {
  /// Starts the whole app signed in as [role], opens [location] with the
  /// app's router and hands back where it ended up.
  Future<String> openAs(
    WidgetTester tester,
    String role,
    String location,
  ) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await tester.runAsync(loadSweepFonts);
    installFakeWebViewPlatform();
    mockSweepPlugins();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(411, 914);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: sweepOverrides(role),
        child: const M4FamilyApp(),
      ),
    );
    await sweepFrames(tester, 6);
    final router = GoRouter.of(tester.element(find.byType(Navigator).first));
    router.go(location);
    await sweepFrames(tester, 8);
    return router.routerDelegate.currentConfiguration.uri.path;
  }

  Future<void> finish(WidgetTester tester) async {
    // Keep the page open for 30 s of test time, as the sweeps do, with short
    // real-time pauses: requests still on their way answer (they finish in
    // real time) and their 15 s time limits end while the app is open, so
    // nothing lands after it is closed.
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await sweepFrames(tester, 6);
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    // Then close it and let every page's timers run out.
    await tester.pumpWidget(const SizedBox());
    await sweepFrames(tester, 30);
  }

  testWidgets('partner: /support/schedule-visit opens the Book Visit form', (
    tester,
  ) async {
    await runIgnoringFontFetch(() async {
      final at = await openAs(tester, 'cp', '/support/schedule-visit');
      expect(at, '/cp/booking/schedule-visit');
      expect(find.byType(CpSiteVisitScreen), findsOneWidget);
      expect(find.byType(ScheduleVisitScreen), findsNothing);
      await finish(tester);
    });
  });

  for (final role in ['user', 'investor']) {
    testWidgets('$role: /support/schedule-visit is still the Schedule Visit '
        'form', (tester) async {
      await runIgnoringFontFetch(() async {
        final at = await openAs(tester, role, '/support/schedule-visit');
        expect(at, '/support/schedule-visit');
        expect(find.byType(ScheduleVisitScreen), findsOneWidget);
        expect(find.byType(CpSiteVisitScreen), findsNothing);
        await finish(tester);
      });
    });
  }

  testWidgets(
    'investor: My Properties is still at /investor/booking/my-bookings',
    (tester) async {
      await runIgnoringFontFetch(() async {
        final at = await openAs(
          tester,
          'investor',
          '/investor/booking/my-bookings',
        );
        expect(at, '/investor/booking/my-bookings');
        expect(find.byType(MyPropertyScreen), findsOneWidget);
        await finish(tester);
      });
    },
  );

  // Linked from the partner's property page, side menu, profile and visits.
  final keptPartnerPages = <String, Type>{
    '/cp/booking/site-visit': CpSiteVisitScreen,
    '/cp/booking/inquiry': CpInquiryScreen,
    '/cp/booking/my-bookings': CpMyBookingsScreen,
  };
  for (final MapEntry(key: path, value: screen) in keptPartnerPages.entries) {
    testWidgets('partner: $path still opens', (tester) async {
      await runIgnoringFontFetch(() async {
        final at = await openAs(tester, 'cp', path);
        expect(at, path);
        expect(find.byType(screen), findsOneWidget);
        await finish(tester);
      });
    });
  }
}
