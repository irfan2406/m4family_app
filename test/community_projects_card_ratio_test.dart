import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/communities/community_projects_screen.dart';
import 'package:m4_mobile/presentation/widgets/home_image_card.dart';

/// Community > "Discover all projects in this community": each project card is
/// a YouTube-style 16:9 thumbnail. The 16:9 frame used to wrap the card's 16dp
/// bottom margin as well, so the visible card came out 16dp short of the ratio
/// (about 1.95:1 on a phone). This measures the card the user actually sees.
class _FakeApiClient extends ApiClient {
  _FakeApiClient() : super(baseUrl: 'http://api.example.com');

  @override
  Future<Response> getCommunityBySlug(String slug) async => Response(
    requestOptions: RequestOptions(path: '/api/catalog/communities/$slug'),
    statusCode: 200,
    data: {
      'status': true,
      'data': {'_id': 'c1', 'title': 'Mazgaon', 'slug': slug},
    },
  );

  @override
  Future<Response> getProjectsByCommunity(String communityId) async => Response(
    requestOptions: RequestOptions(path: '/api/catalog/projects'),
    statusCode: 200,
    data: {
      'status': true,
      // The three projects in the screenshot, with a starting price on the
      // first so the tallest text block is covered.
      'data': [
        {
          '_id': 'p1',
          'title': 'SKAI',
          'status': 'Upcoming',
          'location': {'name': 'Mazgaon'},
          'startingPrice': '₹ 4.5 Cr',
          'heroImage': '/uploads/skai.jpg',
        },
        {
          '_id': 'p2',
          'title': 'Ocean View',
          'status': 'Completed',
          'location': {'name': 'Mazgaon'},
          'heroImage': '/uploads/ocean.jpg',
        },
        {
          '_id': 'p3',
          'title': 'Clédor',
          'status': 'Ongoing',
          'location': {'name': 'Mazgaon'},
          'heroImage': '/uploads/cledor.jpg',
        },
      ],
    },
  );
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  // 320dp is the narrowest handset the app supports, 411dp a common large one.
  for (final dp in <double>[320, 360, 411]) {
    testWidgets('${dp.toInt()}dp: every project card is exactly 16:9', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = Size(dp, 2400);
      addTearDown(tester.view.reset);

      final errors = <FlutterErrorDetails>[];
      final previousOnError = FlutterError.onError;
      FlutterError.onError = errors.add;
      final cards = <String, Rect>{};
      try {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [apiClientProvider.overrideWithValue(_FakeApiClient())],
            child: const MaterialApp(
              home: CommunityProjectsListScreen(slug: 'mazgaon'),
            ),
          ),
        );
        // Not pumpAndSettle: the cards fade in on a staggered animation.
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 300));
        }

        // Names print as they come from the backend.
        for (final title in ['SKAI', 'Ocean View', 'Clédor']) {
          final text = find.text(title);
          expect(text, findsOneWidget, reason: '$title card did not render');
          // HomeImageCard: the 16:9 picture is the clipped card minus its name
          // panel underneath (the gap excluded).
          final clip = tester.getRect(
            find
                .descendant(
                  of: find
                      .ancestor(of: text, matching: find.byType(HomeImageCard))
                      .first,
                  matching: find.byType(ClipRRect),
                )
                .first,
          );
          cards[title] = Rect.fromLTWH(
            clip.left,
            clip.top,
            clip.width,
            clip.height - HomeImageCard.panelHeight,
          );
        }
      } finally {
        FlutterError.onError = previousOnError;
      }

      for (final MapEntry(key: title, value: card) in cards.entries) {
        expect(
          card.width / card.height,
          closeTo(16 / 9, 0.01),
          reason:
              '$title @ ${dp.toInt()}dp is '
              '${card.width.toStringAsFixed(1)}x'
              '${card.height.toStringAsFixed(1)}, not 16:9',
        );
      }

      expect(errors, isEmpty);
    });
  }
}
