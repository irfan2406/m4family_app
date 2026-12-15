import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/communities/community_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/communities/community_projects_screen.dart';

class _FakeApiClient extends ApiClient {
  _FakeApiClient() : super(baseUrl: 'http://api.example.com');

  Response _ok(Object data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getCommunityBySlug(String slug) async =>
      _ok({'_id': 'c1', 'title': 'Mazgaon', 'slug': slug});

  @override
  Future<Response> getProjectsByCommunity(String communityId) async => _ok([]);
}

/// A community's "all properties" page: a plain back arrow with M4 FAMILY in
/// the middle. The page exists twice, from the community and from a link.
void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  final pages = <String, Widget>{
    'from the community': const CommunityProjectsScreen(
      community: {'title': 'Mazgaon'},
      projects: [],
    ),
    'from a link': const CommunityProjectsListScreen(slug: 'mazgaon'),
  };

  for (final MapEntry(key: name, value: page) in pages.entries) {
    for (final width in [320.0, 360.0, 411.0]) {
      testWidgets('$name, ${width.toInt()}dp: arrow left, M4 FAMILY centred', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = Size(width, 800);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [apiClientProvider.overrideWithValue(_FakeApiClient())],
            child: MaterialApp(home: page),
          ),
        );
        await tester.pump(const Duration(seconds: 1));

        expect(find.text('BACK'), findsNothing);
        expect(find.text('COMMUNITY PORTFOLIO'), findsNothing);
        expect(find.text('MAZGAON'), findsOneWidget);

        final title = tester.getRect(find.text('M4 FAMILY'));
        final arrow = tester.getRect(find.byIcon(LucideIcons.arrowLeft));
        expect(title.center.dx, closeTo(width / 2, 0.5));
        expect(arrow.left, inInclusiveRange(20, 26));
        expect(arrow.center.dy, closeTo(title.center.dy, 1.5));
        expect(find.bySemanticsLabel('Back'), findsOneWidget);
      });
    }
  }

  testWidgets('the arrow goes back, also when tapped beside it', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_FakeApiClient())],
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => pages['from the community']!),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final arrow = tester.getRect(find.byIcon(LucideIcons.arrowLeft));
    await tester.tapAt(arrow.centerRight + const Offset(12, 10));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(find.text('M4 FAMILY'), findsNothing);
  });
}
