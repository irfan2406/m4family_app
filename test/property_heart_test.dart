import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/utils/favorites.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_project_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_project_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/projects/project_detail_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_webview_platform.dart';

/// The heart on a property page was never saved: customer and investor forgot
/// it on leaving the page, the partner portal kept it on the phone only. Like
/// the website it now lives on the server: GET /api/user/favorites when the
/// page opens, POST /api/user/favorites {projectId} on a tap (it adds or
/// removes and answers with the new list), and a failed save goes back.
const _id = '6a98267d991fdadba71e825d';
const _project = <String, dynamic>{
  '_id': _id,
  'title': 'Clédor',
  'description': 'A project.',
  'location': 'Mazgaon, Mumbai',
  'completion': 0,
};

class _FakeApi extends ApiClient {
  _FakeApi({Set<String>? saved, this.failPosts = false})
    : saved = saved ?? <String>{},
      super(baseUrl: 'http://localhost');

  /// The server's favourites.
  final Set<String> saved;
  final bool failPosts;
  int reads = 0;
  final posts = <String>[];

  Response _ok(dynamic data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getProjectDetails(String id) async => _ok(_project);
  @override
  Future<Response> getProjectUpdates(String id) async => _ok(const []);
  @override
  Future<Response> getProjectInventory(String id) async => _ok(const []);
  @override
  Future<Response> getProjectProgress(String id) async => _ok(const []);
  @override
  Future<Response> getCpEmployees() async => _ok(const []);

  @override
  Future<Response> getFavorites() async {
    reads++;
    return _ok(saved.toList());
  }

  @override
  Future<Response> toggleFavorite(String projectId) async {
    posts.add(projectId);
    if (failPosts) {
      throw DioException(
        requestOptions: RequestOptions(path: '/api/user/favorites'),
        type: DioExceptionType.connectionError,
      );
    }
    if (!saved.remove(projectId)) saved.add(projectId);
    return _ok(saved.toList());
  }
}

class _FixedAuth extends AuthNotifier {
  _FixedAuth(super.api) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: const {'fullName': 'Test User'},
      bootstrapped: true,
    );
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    installFakeWebViewPlatform();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('favoriteIdsFrom', () {
    test('a list of ids, or of projects', () {
      expect(
        favoriteIdsFrom({
          'status': true,
          'data': ['a', 'b'],
        }),
        {'a', 'b'},
      );
      expect(
        favoriteIdsFrom({
          'status': true,
          'data': [
            {'_id': 'a'},
            {'id': 'b'},
          ],
        }),
        {'a', 'b'},
      );
    });

    test('a refusal or no list is not an answer', () {
      expect(favoriteIdsFrom({'status': false, 'data': []}), isNull);
      expect(favoriteIdsFrom({'status': true, 'data': {}}), isNull);
      expect(favoriteIdsFrom('nope'), isNull);
    });
  });

  test('favoriteProjectId skips a route slug', () {
    expect(favoriteProjectId(['cledor', null, _id]), _id);
    expect(favoriteProjectId(['cledor', '']), isNull);
  });

  group('FavoriteHeart', () {
    test('reads once per id, and a failed read can be tried again', () async {
      final api = _FakeApi(saved: {_id});
      final heart = FavoriteHeart();
      expect(await heart.load(api, _id), isTrue);
      expect(await heart.load(api, _id), isNull);
      expect(api.reads, 1);
      expect(await heart.load(api, null), isNull);
    });

    test("a tap shows the server's answer; a failed one goes back", () async {
      final api = _FakeApi();
      final heart = FavoriteHeart();
      expect(await heart.tap(api, _id, true), isTrue);
      expect(api.saved, {_id});
      expect(await heart.tap(api, _id, false), isFalse);
      expect(api.saved, isEmpty);
      expect(await heart.tap(_FakeApi(failPosts: true), _id, true), isFalse);
    });

    test('a refused tap goes back', () async {
      final api = _RefusingApi();
      expect(await FavoriteHeart().tap(api, _id, true), isFalse);
    });
  });

  Future<void> pump(WidgetTester t, Widget page, _FakeApi api) async {
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = const Size(411, 900);
    addTearDown(t.view.reset);
    // These big pages report harness-only errors (no image cache, test
    // fonts); they are not what this checks.
    final previous = FlutterError.onError;
    FlutterError.onError = (_) {};
    addTearDown(() => FlutterError.onError = previous);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => _FixedAuth(api)),
        ],
        child: MaterialApp(home: page),
      ),
    );
    await settle(t);
  }

  Finder filled() => find.byIcon(Icons.favorite, skipOffstage: false);

  Future<void> tapHeart(WidgetTester t) async {
    final heart = find.byIcon(
      filled().evaluate().isEmpty ? LucideIcons.heart : Icons.favorite,
    );
    await t.tap(heart.first, warnIfMissed: false);
    await settle(t);
  }

  final pages = <String, Widget Function()>{
    'customer': () =>
        const ProjectDetailScreen(projectId: _id, projectData: _project),
    'investor': () => const InvestorProjectDetailScreen(
      projectId: _id,
      projectData: _project,
    ),
    'partner': () =>
        const CpProjectDetailScreen(projectId: _id, projectData: _project),
  };

  for (final entry in pages.entries) {
    group('${entry.key} property page', () {
      testWidgets('a saved favourite opens with a full heart', (t) async {
        final api = _FakeApi(saved: {_id});
        await pump(t, entry.value(), api);
        expect(api.reads, 1);
        expect(filled(), findsOneWidget);
        expect(api.posts, isEmpty);
      });

      testWidgets('a tap is saved on the server, and a second one removes it', (
        t,
      ) async {
        final api = _FakeApi();
        await pump(t, entry.value(), api);
        expect(filled(), findsNothing);

        await tapHeart(t);
        expect(api.posts, [_id]);
        expect(api.saved, {_id});
        expect(filled(), findsOneWidget);

        await tapHeart(t);
        expect(api.posts, [_id, _id]);
        expect(api.saved, isEmpty);
        expect(filled(), findsNothing);
        await settle(t, 6); // the toast times out
      });

      testWidgets('a save that fails goes back', (t) async {
        final api = _FakeApi(failPosts: true);
        await pump(t, entry.value(), api);
        await tapHeart(t);
        expect(api.posts, [_id]);
        expect(filled(), findsNothing);
        await settle(t, 6);
      });
    });
  }

  group('partner: hearts kept only on the phone before', () {
    testWidgets('move to the server once, then leave the phone', (t) async {
      SharedPreferences.setMockInitialValues({
        'cp_favorites': [_id, 'other-project'],
      });
      final api = _FakeApi();
      await pump(t, pages['partner']!(), api);
      expect(api.posts, [_id]);
      expect(api.saved, {_id});
      expect(filled(), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('cp_favorites'), ['other-project']);
    });

    testWidgets('already on the server: nothing is sent', (t) async {
      SharedPreferences.setMockInitialValues({
        'cp_favorites': [_id],
      });
      final api = _FakeApi(saved: {_id});
      await pump(t, pages['partner']!(), api);
      expect(api.posts, isEmpty);
      expect(filled(), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('cp_favorites'), isEmpty);
    });

    testWidgets('a failed move stays on the phone for next time', (t) async {
      SharedPreferences.setMockInitialValues({
        'cp_favorites': [_id],
      });
      final api = _FakeApi(failPosts: true);
      await pump(t, pages['partner']!(), api);
      expect(api.posts, [_id]);
      expect(filled(), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('cp_favorites'), [_id]);
    });
  });
}

Future<void> settle(WidgetTester t, [int frames = 6]) async {
  for (var i = 0; i < frames; i++) {
    await t.pump(const Duration(milliseconds: 300));
  }
}

class _RefusingApi extends ApiClient {
  _RefusingApi() : super(baseUrl: 'http://localhost');

  @override
  Future<Response> toggleFavorite(String projectId) async => Response(
    requestOptions: RequestOptions(path: '/api/user/favorites'),
    statusCode: 200,
    data: {'status': false, 'message': 'User not found'},
  );
}
