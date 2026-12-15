import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/communities/community_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/communities/community_list_screen.dart';
import 'package:m4_mobile/presentation/screens/communities/community_projects_screen.dart';
import 'package:m4_mobile/presentation/widgets/nav_swipe.dart';
import 'package:m4_mobile/presentation/widgets/status_bar_icons.dart';

import 'support/fake_webview_platform.dart';

class _FakeApiClient extends ApiClient {
  _FakeApiClient() : super(baseUrl: 'http://api.example.com');

  Response _ok(Object data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getCommunities() async => _ok([]);

  @override
  Future<Response> getCommunityBySlug(String slug) async =>
      _ok({'_id': 'c1', 'title': 'Mazgaon', 'slug': slug});

  @override
  Future<Response> getProjectsByCommunity(String communityId) async => _ok([]);
}

/// The phone's time, signal and battery icons: dark on cream pages, white on
/// green ones. Cream community pages used to keep the green home's white icons.
void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    // The community page embeds a map.
    installFakeWebViewPlatform();
  });

  Brightness? icons() => SystemChrome.latestStyle?.statusBarIconBrightness;

  /// A green page with white icons that opens [page] on top.
  Future<void> openFromGreen(WidgetTester tester, Widget page) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 900);
    tester.view.padding = const FakeViewPadding(top: 40, bottom: 24);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_FakeApiClient())],
        child: MaterialApp(
          theme: M4Theme.lightTheme,
          home: StatusBarIcons(
            background: const Color(0xFF0C312B),
            child: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => page),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(icons(), Brightness.light);
    await tester.tap(find.text('open'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  const community = {'_id': 'c1', 'title': 'Mazgaon', 'slug': 'mazgaon'};
  final pages = <String, Widget>{
    'community page': const CommunityDetailScreen(community: community),
    'all properties': const CommunityProjectsScreen(
      community: community,
      projects: [],
    ),
    'all properties from a link': const CommunityProjectsListScreen(
      slug: 'mazgaon',
    ),
    'communities list': const CommunityListScreen(),
  };
  for (final MapEntry(key: name, value: page) in pages.entries) {
    testWidgets('$name: dark icons, white again after going back', (
      tester,
    ) async {
      await openFromGreen(tester, page);
      expect(icons(), Brightness.dark);
      // Never paints the bottom system bar.
      expect(SystemChrome.latestStyle?.systemNavigationBarColor, isNull);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(icons(), Brightness.light);
    });
  }

  testWidgets('a portal follows the colour of the open tab', (tester) async {
    tester.view.padding = const FakeViewPadding(top: 40, bottom: 24);
    addTearDown(tester.view.reset);
    Widget shell(int index) => MaterialApp(
      home: NavSwipe(
        index: index,
        onIndexChanged: (_) {},
        backgroundOf: (i) => (i == 0 ? M4Theme.darkTheme : M4Theme.lightTheme)
            .scaffoldBackgroundColor,
        children: const [SizedBox(), SizedBox()],
      ),
    );
    for (final (tab, expected) in [
      (0, Brightness.light),
      (1, Brightness.dark),
      (0, Brightness.light),
    ]) {
      await tester.pumpWidget(shell(tab));
      await tester.pump();
      expect(icons(), expected, reason: 'tab $tab');
    }
  });
}
