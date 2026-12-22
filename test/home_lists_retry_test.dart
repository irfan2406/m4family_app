import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/utils/load_retry.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_home_screen.dart';
import 'package:m4_mobile/presentation/screens/home/dashboard_screen.dart';
import 'package:m4_mobile/presentation/screens/home/guest_dashboard_screen.dart'
    show GuestDashboardScreen, guestHomeCacheProvider, GuestHomeData;
import 'package:m4_mobile/presentation/screens/investor/investor_home_screen.dart';
import 'package:m4_mobile/presentation/widgets/home_image_card.dart';

/// Home > COMMUNITIES / MEDIA showed "NO COMMUNITIES YET" when the first
/// load failed (the app was opened while the phone was asleep, so it had no
/// internet), and stayed empty until the app was restarted, although the
/// server had them. Every portal's home now tries again by itself, and
/// communities and media no longer fail together.
class _FlakyApi extends ApiClient {
  _FlakyApi({this.communityFailures = 0, this.mediaFailures = 0})
    : super(baseUrl: 'http://api.example.com');

  /// How many of the first calls fail (no internet).
  int communityFailures;
  int mediaFailures;
  int communityCalls = 0;
  int mediaCalls = 0;

  Response _ok(String path, dynamic data) => Response(
    requestOptions: RequestOptions(path: path),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  DioException _offline(String path) => DioException(
    requestOptions: RequestOptions(path: path),
    type: DioExceptionType.connectionError,
  );

  @override
  Future<Response> getCommunities() async {
    communityCalls++;
    if (communityFailures > 0) {
      communityFailures--;
      throw _offline('/api/catalog/communities');
    }
    return _ok('/api/catalog/communities', const [
      {
        '_id': 'c1',
        'title': 'Mazgaon',
        'slug': 'mazgaon',
        'image': '/uploads/media/mazgaon.jpg',
      },
    ]);
  }

  @override
  Future<Response> getContent(
    String type, {
    String role = 'guest',
    String? projectId,
  }) async {
    if (type != 'media') return _ok('/api/content', const []);
    mediaCalls++;
    if (mediaFailures > 0) {
      mediaFailures--;
      throw _offline('/api/content');
    }
    return _ok('/api/content', const [
      {
        '_id': 'm1',
        'title': 'SKAI Walkthrough',
        'slug': 'skai',
        'type': 'media',
        'image': '/uploads/media/skai.jpg',
      },
    ]);
  }

  @override
  Future<Response> getPublicConfig() async =>
      _ok('/api/config', <String, dynamic>{});
}

class _FixedAuth extends AuthNotifier {
  _FixedAuth(super.api, Map<String, dynamic> user) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: user,
      bootstrapped: true,
    );
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  group('LoadRetry', () {
    testWidgets('waits 3, 6, 12, 24, then 30 seconds; stops on success', (
      tester,
    ) async {
      final retry = LoadRetry();
      addTearDown(retry.dispose);
      var runs = 0;
      void load() => runs++;

      for (final (wait, expected) in [(3, 1), (6, 2), (12, 3), (24, 4)]) {
        retry.failed(load);
        // Asking twice while one is waiting does not double up.
        retry.failed(load);
        await tester.pump(Duration(seconds: wait) - const Duration(seconds: 1));
        expect(runs, expected - 1);
        await tester.pump(const Duration(seconds: 1));
        expect(runs, expected);
      }
      retry.failed(load);
      await tester.pump(const Duration(seconds: 30));
      expect(runs, 5);
      retry.failed(load);
      await tester.pump(const Duration(seconds: 30));
      expect(runs, 6);

      // Success cancels the waiting retry and resets to the short wait.
      retry.failed(load);
      retry.succeeded();
      await tester.pump(const Duration(seconds: 60));
      expect(runs, 6);
      retry.failed(load);
      await tester.pump(const Duration(seconds: 3));
      expect(runs, 7);
    });

    testWidgets('nothing runs after dispose', (tester) async {
      final retry = LoadRetry();
      var runs = 0;
      retry.failed(() => runs++);
      retry.dispose();
      await tester.pump(const Duration(seconds: 10));
      expect(runs, 0);
    });
  });

  final portals = <String, Widget Function()>{
    'guest': () => const GuestDashboardScreen(),
    'customer': () => const DashboardScreen(),
    'partner': () => const CpHomeScreen(),
    'investor': () => const InvestorHomeScreen(),
  };

  Future<void> pumpHome(WidgetTester tester, Widget home, _FlakyApi api) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          projectsProvider.overrideWith((ref) async => const <dynamic>[]),
          // Skip the on-disk copies (real file reads never finish in a
          // widget test): the test is about the network load. One project
          // already in memory is what lets the investor home skip its own.
          guestHomeCacheProvider.overrideWith(
            (ref) => const GuestHomeData(
              projects: [
                {'_id': 'p1', 'title': 'SKAI', 'status': 'Ongoing'},
              ],
              communities: [],
              media: [],
            ),
          ),
          authProvider.overrideWith(
            (ref) => _FixedAuth(api, const {'_id': 'u1', 'fullName': 'Test'}),
          ),
        ],
        child: MaterialApp(home: Scaffold(body: home)),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Finder communityCard() => find.descendant(
    of: find.byType(HomeImageCard),
    matching: find.text('Mazgaon'),
  );

  for (final entry in portals.entries) {
    testWidgets('${entry.key}: communities come back by themselves', (
      tester,
    ) async {
      // The first two tries fail, as when opened with no internet.
      final api = _FlakyApi(communityFailures: 2, mediaFailures: 2);
      await pumpHome(tester, entry.value(), api);
      expect(communityCard(), findsNothing, reason: 'first try failed');

      // 3s, then 6s later: the third try works, with no restart.
      await tester.pump(const Duration(seconds: 3));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      await tester.pump(const Duration(seconds: 6));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(communityCard(), findsOneWidget);
      expect(api.communityCalls, 3);
      expect(api.mediaCalls, 3);

      // Then it stops asking.
      await tester.pump(const Duration(seconds: 60));
      expect(api.communityCalls, 3);
      expect(api.mediaCalls, 3);
      tester.takeException();
    });

    testWidgets('${entry.key}: a failed media load does not empty communities', (
      tester,
    ) async {
      final api = _FlakyApi(mediaFailures: 1);
      await pumpHome(tester, entry.value(), api);
      expect(communityCard(), findsOneWidget);
      // Media is tried again by itself.
      await tester.pump(const Duration(seconds: 3));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(api.mediaCalls, 2);
      expect(communityCard(), findsOneWidget);
      await tester.pump(const Duration(seconds: 60));
      expect(api.mediaCalls, 2);
      tester.takeException();
    });
  }
}
