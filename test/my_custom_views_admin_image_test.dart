import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/custom_views_provider.dart';
import 'package:m4_mobile/presentation/screens/custom_views/my_custom_views_screen.dart';

/// My Custom Views (customer and investor): the picture at the top was fixed
/// inside the app (assets/custom_view_1.png), so the admin could not change
/// it. It now comes from the Admin Panel — `customization_my_views_image` in
/// GET /api/config — and the app's own picture stays as the stand-in when
/// none is set or the admin's fails to load.
class _FakeApi extends ApiClient {
  _FakeApi(this.config) : super(baseUrl: 'https://api.example.com');

  Map<String, dynamic> config;
  int configCalls = 0;

  @override
  Future<Response> getPublicConfig() async {
    configCalls++;
    return Response(
      requestOptions: RequestOptions(path: '/api/config'),
      statusCode: 200,
      data: {'status': true, 'data': config},
    );
  }

  @override
  Future<Response> getMyUnits() async => Response(
    requestOptions: RequestOptions(path: '/api/customization/my-units'),
    statusCode: 200,
    data: {'status': true, 'data': const []},
  );

  @override
  Future<Response> getMyCustomViews() async => Response(
    requestOptions: RequestOptions(path: '/api/custom-views/my'),
    statusCode: 200,
    data: {'status': true, 'data': const []},
  );
}

class _Investor extends AuthNotifier {
  _Investor(super.api) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: {'_id': 'u1', 'role': 'investor'},
      bootstrapped: true,
    );
  }
}

const _admin = '/uploads/media/med-my-views.jpg';
const _adminUrl = 'https://api.example.com/uploads/media/med-my-views.jpg';
const _wizardPicture = '/uploads/media/med-wizard-banner.jpg';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  group('reading the setting', () {
    String resolve(String? url) =>
        (url == null || url.isEmpty) ? '' : 'https://api.example.com$url';

    test('an /uploads path is resolved against the API host', () {
      final page = parseCustomizationPage({
        'data': {'customization_my_views_image': _admin},
      }, resolve);
      expect(page.myViewsImage, _adminUrl);
    });

    test('missing, empty or blank means "none set"', () {
      for (final data in [
        <String, dynamic>{},
        {'customization_my_views_image': ''},
        {'customization_my_views_image': '   '},
        {'customization_my_views_image': null},
      ]) {
        expect(
          parseCustomizationPage({'data': data}, resolve).myViewsImage,
          '',
          reason: '$data',
        );
      }
    });

    test('it is separate from the steps page picture', () {
      final page = parseCustomizationPage({
        'data': {'customization_hero_image': _wizardPicture},
      }, resolve);
      expect(page.heroImage, isNotEmpty);
      expect(page.myViewsImage, '');
    });
  });

  Future<(ProviderContainer, _FakeApi)> open(
    WidgetTester tester,
    Map<String, dynamic> config,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 1600);
    addTearDown(tester.view.reset);
    final api = _FakeApi(config);
    final c = ProviderContainer(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        authProvider.overrideWith((ref) => _Investor(api)),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: MyCustomViewsScreen()),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    return (c, api);
  }

  Finder appPicture() => find.byWidgetPredicate(
    (w) =>
        w is Image &&
        w.image is AssetImage &&
        (w.image as AssetImage).assetName == 'assets/custom_view_1.png',
  );

  Finder adminPicture([String url = _adminUrl]) => find.byWidgetPredicate(
    (w) => w is CachedNetworkImage && w.imageUrl == url,
  );

  testWidgets('nothing set: the app\'s own picture, as before', (tester) async {
    await open(tester, {});
    expect(appPicture(), findsOneWidget);
    expect(find.byType(CachedNetworkImage), findsNothing);
  });

  testWidgets('the steps page picture is not used here', (tester) async {
    await open(tester, {'customization_hero_image': _wizardPicture});
    expect(appPicture(), findsOneWidget);
    expect(find.byType(CachedNetworkImage), findsNothing);
  });

  testWidgets('set by the admin: their picture, not the app\'s', (
    tester,
  ) async {
    await open(tester, {'customization_my_views_image': _admin});
    expect(adminPicture(), findsOneWidget);
    expect(appPicture(), findsNothing);
    final image = tester.widget<CachedNetworkImage>(adminPicture());
    expect(image.fit, BoxFit.cover);
    expect(image.fadeInDuration, Duration.zero);
    // A picture that fails to load falls back to the app's own.
    final fallback = image.errorWidget!(
      tester.element(adminPicture()),
      _adminUrl,
      Exception('404'),
    );
    expect(fallback, isA<Image>());
    expect(
      ((fallback as Image).image as AssetImage).assetName,
      'assets/custom_view_1.png',
    );
  });

  testWidgets('same box as before: 240 high, rounded, light fade on top', (
    tester,
  ) async {
    await open(tester, {'customization_my_views_image': _admin});
    final box = find.ancestor(
      of: adminPicture(),
      matching: find.byType(ClipRRect),
    );
    expect(box, findsOneWidget);
    expect(
      tester.widget<ClipRRect>(box).borderRadius,
      BorderRadius.circular(40),
    );
    expect(tester.getSize(box).height, 240);
    expect(tester.getSize(box).width, 411 - 48);
  });

  testWidgets('an admin change shows without reopening the page', (
    tester,
  ) async {
    final (c, api) = await open(tester, {});
    expect(appPicture(), findsOneWidget);
    // LiveSyncScope re-reads the settings like this when /api/config changes.
    api.config = {'customization_my_views_image': _admin};
    c.invalidate(customizationPageProvider);
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(adminPicture(), findsOneWidget);
    expect(appPicture(), findsNothing);

    // Cleared by the admin: back to the app's own picture.
    api.config = {};
    c.invalidate(customizationPageProvider);
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(appPicture(), findsOneWidget);
    expect(find.byType(CachedNetworkImage), findsNothing);
  });

  testWidgets('opening the page again reads the setting again', (tester) async {
    final (c, api) = await open(tester, {});
    final before = api.configCalls;
    expect(before, 1);
    api.config = {'customization_my_views_image': _admin};
    // Leave and come back (the settings copy stays in memory meanwhile).
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: SizedBox()),
      ),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: MyCustomViewsScreen()),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(api.configCalls, before + 1);
    expect(adminPicture(), findsOneWidget);
  });
}
