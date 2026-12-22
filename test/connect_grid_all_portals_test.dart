import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_home_screen.dart';
import 'package:m4_mobile/presentation/screens/home/dashboard_screen.dart';
import 'package:m4_mobile/presentation/screens/home/guest_dashboard_screen.dart'
    show GuestDashboardScreen, guestHomeCacheProvider, GuestHomeData;
import 'package:m4_mobile/presentation/screens/investor/investor_home_screen.dart';
import 'package:m4_mobile/presentation/widgets/connect_grid.dart';

/// Home > "EXPLORE, CONNECT AND ENGAGE WITH US".
///
/// The four portals each drew this section their own way (different title
/// and line sizes, icons, corners; the investor grid had a fixed cell height
/// that overflowed on narrow phones). All four now use the one ConnectGrid,
/// so they look the same, and it must fit every phone width.
class _FakeApiClient extends ApiClient {
  _FakeApiClient() : super(baseUrl: 'http://api.example.com');

  Response _ok(String path, dynamic data) => Response(
    requestOptions: RequestOptions(path: path),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getCommunities() async =>
      _ok('/api/catalog/communities', const []);

  @override
  Future<Response> getPublicConfig() async =>
      _ok('/api/config', <String, dynamic>{});

  @override
  Future<Response> getContent(
    String type, {
    String role = 'guest',
    String? projectId,
  }) async => _ok('/api/content', const []);
}

const _subtitles = [
  'Browse our portfolio of properties',
  'Schedule a visit to our show apartment',
  'Watch films and view property renders',
  'Register your interest in our properties',
];

const _titles = [
  'EXPLORE PROPERTIES',
  'BOOK A VIEWING',
  'MEDIA GALLERY',
  'REGISTER INTEREST',
];

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  void checkTexts(WidgetTester tester) {
    for (final s in _subtitles) {
      final text = tester.widget<Text>(find.text(s));
      expect(text.style!.fontSize, 11, reason: s);
      expect(text.style!.fontWeight, FontWeight.w500, reason: s);
      expect(text.style!.color!.a, closeTo(0.68, 0.01), reason: s);
      // No line limit, so nothing is cut with "…".
      expect(text.maxLines, isNull, reason: s);
      expect(text.overflow, isNull, reason: s);
    }
    for (final s in _titles) {
      final text = tester.widget<Text>(find.text(s));
      expect(text.style!.fontSize, 15, reason: s);
      expect(text.maxLines, isNull, reason: s);
    }
  }

  // The widget alone, on every phone width, on the dark and the light page.
  for (final dark in [true, false]) {
    for (final width in [320.0, 360.0, 411.0, 600.0]) {
      testWidgets(
        '${dark ? 'dark' : 'light'} ${width.toInt()}dp: fits, nothing cut',
        (tester) async {
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = Size(width, 1400);
          addTearDown(tester.view.reset);
          var taps = <String>[];
          await tester.pumpWidget(
            MaterialApp(
              theme: dark ? M4Theme.darkTheme : M4Theme.lightTheme,
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: ConnectGrid(
                    onExploreProperties: () => taps.add('explore'),
                    onBookViewing: () => taps.add('book'),
                    onMediaGallery: () => taps.add('media'),
                    onRegisterInterest: () => taps.add('register'),
                  ),
                ),
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          checkTexts(tester);

          // Two cells per row, side by side, each inside the screen.
          final a = tester.getRect(find.text(_titles[0]));
          final b = tester.getRect(find.text(_titles[1]));
          expect(a.top, b.top);
          expect(a.right, lessThan(b.left));
          expect(b.right, lessThanOrEqualTo(width));

          // Each cell does its own job.
          for (final t in _titles) {
            await tester.tap(find.text(t));
          }
          expect(taps, ['explore', 'book', 'media', 'register']);
          taps = [];
        },
      );
    }
  }

  // Every portal's home uses it.
  final portals = <String, Widget Function()>{
    'guest': () => const GuestDashboardScreen(),
    'customer': () => const DashboardScreen(),
    'partner': () => const CpHomeScreen(),
    'investor': () => const InvestorHomeScreen(),
  };
  for (final entry in portals.entries) {
    for (final width in [320.0, 411.0]) {
      testWidgets('${entry.key} home ${width.toInt()}dp uses the shared grid', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = Size(width, 6000);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              apiClientProvider.overrideWithValue(_FakeApiClient()),
              projectsProvider.overrideWith((ref) async => const <dynamic>[]),
              guestHomeCacheProvider.overrideWith(
                (ref) => const GuestHomeData(
                  projects: [],
                  communities: [],
                  media: [],
                ),
              ),
            ],
            child: MaterialApp(home: Scaffold(body: entry.value())),
          ),
        );
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 300));
        }
        expect(tester.takeException(), isNull);
        expect(find.byType(ConnectGrid), findsOneWidget);
        checkTexts(tester);
      });
    }
  }
}
