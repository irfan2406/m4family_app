import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_home_screen.dart';
import 'package:m4_mobile/presentation/screens/home/dashboard_screen.dart';
import 'package:m4_mobile/presentation/screens/home/guest_dashboard_screen.dart'
    show GuestDashboardScreen, guestHomeCacheProvider, GuestHomeData;
import 'package:m4_mobile/presentation/screens/investor/investor_home_screen.dart';
import 'package:m4_mobile/presentation/widgets/home_image_card.dart';

/// Every portal's home: the one community used to leave an empty strip on the
/// right, and the Partner/Investor underline covered only part of the word.
const _community = {'_id': 'c1', 'title': 'Mazgaon', 'image': '/u/m.jpg'};
final _projects = [
  for (final t in ['Skai', 'Ocean View', 'Cledor'])
    {
      '_id': t,
      'title': t,
      'status': 'Ongoing',
      'location': {'name': 'Mazgaon'},
      'heroImage': '/u/p.jpg',
    },
];

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://api.example.com');

  Response _ok(Object? data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getCommunities() async => _ok(const [_community]);

  @override
  Future<Response> getPublicConfig() async => _ok(<String, dynamic>{});

  @override
  Future<Response> getContent(
    String type, {
    String role = 'guest',
    String? projectId,
  }) async => _ok(const []);
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    // Without it the saved-session check fails the customer tests at random.
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  final portals = <String, Widget Function()>{
    'guest': () => const GuestDashboardScreen(),
    'customer': () => const DashboardScreen(),
    'cp': () => const CpHomeScreen(),
    'investor': () => const InvestorHomeScreen(),
  };

  for (final MapEntry(key: portal, value: build) in portals.entries) {
    for (final width in [320.0, 360.0, 411.0, 800.0]) {
      testWidgets('$portal at ${width.toInt()}dp: one full-width card '
          'at a time, the underline spans the word', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = Size(width, 2400);
        addTearDown(tester.view.reset);
        // Other parts of these pages overflow with the wide test font.
        final original = FlutterError.onError;
        final errors = <String>[];
        FlutterError.onError = (d) => errors.add(d.toString());
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              apiClientProvider.overrideWithValue(_FakeApi()),
              projectsProvider.overrideWith((ref) async => _projects),
              guestHomeCacheProvider.overrideWith(
                (ref) => GuestHomeData(
                  projects: _projects,
                  communities: const [_community],
                  media: const [],
                ),
              ),
            ],
            child: MaterialApp(home: Scaffold(body: build())),
          ),
        );
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await settle(tester);

        Finder clip(int i) => find
            .descendant(
              of: find.byType(HomeImageCard).at(i),
              matching: find.byType(ClipRRect),
            )
            .first;

        // One community: the same margin on both sides, at 16:9.
        final single = tester.getRect(clip(0));
        final left = single.left;
        final right = width - single.right;
        final ratio =
            single.width / (single.height - HomeImageCard.panelHeight);

        final word = find.text('COMMUNITIES').first;
        final underline = tester.getRect(
          find
              .ancestor(
                of: word,
                matching: find.byWidgetPredicate((w) {
                  final d = w is Container ? w.decoration : null;
                  final b = d is BoxDecoration ? d.border : null;
                  return b is Border && b.bottom.width == 2;
                }),
              )
              .first,
        );
        final text = tester.getRect(word);

        // Three properties: one whole card at a time, however it is swiped.
        await tester.ensureVisible(find.text('PROPERTIES').first);
        await settle(tester);
        await tester.tap(find.text('PROPERTIES').first);
        await settle(tester);

        final row = find.byType(HomeCardRow);

        /// The cards with any part inside the row, left to right, by name.
        Map<String, Rect> shown() {
          final frame = tester.getRect(
            find.descendant(of: row, matching: find.byType(ListView)),
          );
          return {
            for (final p in _projects)
              for (final e
                  in find
                      .descendant(
                        of: row,
                        matching: find.text(p['title']! as String),
                      )
                      .evaluate())
                if (tester.getRect(
                      find
                          .descendant(
                            of: find.ancestor(
                              of: find.byWidget(e.widget),
                              matching: find.byType(HomeImageCard),
                            ),
                            matching: find.byType(ClipRRect),
                          )
                          .first,
                    )
                    case final r
                    when r.right > frame.left + 0.01 &&
                        r.left < frame.right - 0.01)
                  p['title']! as String: r,
          };
        }

        final seen = <String, Map<String, Rect>>{};
        seen['Skai'] = shown();
        // A nudge springs back to the same card.
        await tester.timedDrag(
          row,
          Offset(-width * 0.2, 0),
          const Duration(milliseconds: 900),
        );
        await settle(tester);
        final afterNudge = shown().keys.toList();
        // However hard the flick, only the next card.
        await tester.fling(row, Offset(-width * 0.4, 0), 6000);
        await settle(tester);
        seen['Ocean View'] = shown();
        // A slow drag past the middle.
        await tester.timedDrag(
          row,
          Offset(-width * 0.7, 0),
          const Duration(milliseconds: 900),
        );
        await settle(tester);
        seen['Cledor'] = shown();
        // Back again to the middle one, then turn the phone.
        await tester.fling(row, Offset(width * 0.4, 0), 2000);
        await settle(tester);
        tester.view.physicalSize = Size(width + 137, 2400);
        await settle(tester);
        final turned = shown();

        // Another tab and back: the first card again.
        await tester.ensureVisible(find.text('COMMUNITIES').first);
        await tester.tap(find.text('COMMUNITIES').first);
        await settle(tester);
        await tester.ensureVisible(find.text('PROPERTIES').first);
        await tester.tap(find.text('PROPERTIES').first);
        await settle(tester);
        final again = shown().keys.toList();

        await tester.pumpWidget(const SizedBox());
        FlutterError.onError = original;

        expect(
          errors.where((e) => e.contains('home_image_card.dart')),
          isEmpty,
        );
        expect(left, 24);
        expect(right, closeTo(24, 0.01));
        expect(ratio, closeTo(16 / 9, 0.001));
        expect(underline.width, closeTo(text.width, 0.01));
        for (final MapEntry(key: name, value: cards) in seen.entries) {
          expect(cards.keys, [name]);
          expect(cards[name]!.left, closeTo(24, 0.5), reason: name);
          expect(cards[name]!.right, closeTo(width - 24, 0.5), reason: name);
          expect(cards[name]!.height, closeTo(single.height, 0.01));
        }
        expect(afterNudge, ['Skai']);
        expect(turned.keys, ['Ocean View']);
        expect(turned['Ocean View']!.left, closeTo(24, 0.5));
        expect(turned['Ocean View']!.right, closeTo(width + 137 - 24, 0.5));
        expect(again, ['Skai']);
      });
    }
  }
}
