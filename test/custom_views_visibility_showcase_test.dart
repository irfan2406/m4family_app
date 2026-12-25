import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';
import 'package:m4_mobile/presentation/screens/custom_views/allotted_flat_gate.dart';
import 'package:m4_mobile/presentation/screens/custom_views/custom_views_screen.dart';
import 'package:m4_mobile/presentation/screens/custom_views/guest_custom_views_screen.dart';
import 'package:m4_mobile/presentation/widgets/custom_views_enquiry.dart';
import 'package:m4_mobile/presentation/widgets/custom_views_showcase.dart';

/// Backend, 24 Dec 2026:
/// - customization_is_visible false hides the guest Custom Views title and
///   text too (the customer screen already hid its intro);
/// - a signed-in person with no allotted flat sees the Showcase pictures
///   under "Opens at allotment" (new on the website).
class _FakeApi extends ApiClient {
  _FakeApi({this.units = const [], this.config = const {}})
    : super(baseUrl: 'http://localhost');

  final List<Map<String, dynamic>> units;
  final Map<String, dynamic> config;
  int showcaseCalls = 0;

  Response _ok(Object? data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getPublicConfig() async => _ok({
    'customization_hero_title': 'Exquisite selection only for discerning few',
    'customization_description': 'Experience the pinnacle of luxury.',
    'customization_cta_text': 'Start Customising',
    ...config,
  });

  @override
  Future<Response> getContent(
    String type, {
    String role = 'guest',
    String? projectId,
  }) async {
    if (type != 'showcase') return _ok(const []);
    showcaseCalls++;
    return _ok(const [
      {'title': 'Living room', 'thumbnail': '/uploads/media/living.jpg'},
      {'title': '', 'coverImage': '/uploads/media/untitled.webp'},
      {'title': 'No picture yet'},
    ]);
  }

  @override
  Future<Response> getMyUnits() async => _ok(units);

  @override
  Future<Response> getMyCustomViews() async => _ok(const []);

  @override
  Future<Response> getCustomizationOptions({String? projectId}) async =>
      _ok(const []);

  @override
  Future<Response> getCustomViewsConfig(
    String projectId,
    String config,
  ) async => _ok(null);
}

const _booking = {
  'type': 'Booking',
  'bookingId': 'b1',
  'projectId': 'p1',
  'projectName': 'Skai',
  'unitNumber': 'A-101',
  'config': '2 TYPE 2',
  'customizationStatus': 'NOT_STARTED',
};

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  Future<void> pump(WidgetTester tester, _FakeApi api, Widget screen) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          projectsProvider.overrideWith(
            (ref) async => const [
              {'_id': 'p1', 'title': 'Skai'},
            ],
          ),
        ],
        child: MaterialApp(home: screen),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  /// The Showcase pictures on screen, by uploaded file.
  List<String> showcaseFiles(WidgetTester tester) => tester
      .widgetList<ShowcasePicture>(find.byType(ShowcasePicture))
      .map((p) => p.image.split('/').last)
      .toList();

  group('parseShowcaseItems', () {
    test('keeps untitled posts and skips those without a picture', () {
      final items = parseShowcaseItems({
        'data': [
          {'title': ' Kitchen ', 'image': '/a.jpg'},
          {'title': '', 'thumbnail': '/b.jpg'},
          {'coverImage': '/c.jpg'},
          {'title': 'Nothing'},
          'not a post',
        ],
      }, (u) => 'https://x$u');
      expect(items, [
        {'title': 'Kitchen', 'image': 'https://x/a.jpg'},
        {'title': '', 'image': 'https://x/b.jpg'},
        {'title': '', 'image': 'https://x/c.jpg'},
      ]);
    });

    test('an unexpected answer gives no pictures', () {
      expect(parseShowcaseItems(null, (u) => u), isEmpty);
      expect(parseShowcaseItems({'data': 'x'}, (u) => u), isEmpty);
    });
  });

  group('guest Custom Views', () {
    testWidgets('visible: title, text and pictures', (tester) async {
      await pump(tester, _FakeApi(), const GuestCustomViewsScreen());
      expect(
        find.text('EXQUISITE SELECTION ONLY FOR DISCERNING FEW'),
        findsOneWidget,
      );
      expect(find.text('Experience the pinnacle of luxury.'), findsOneWidget);
      expect(showcaseFiles(tester), ['living.jpg', 'untitled.webp']);
    });

    testWidgets('customization_is_visible false hides the title and text, '
        'the pictures stay', (tester) async {
      for (final off in <Object>[false, 'false']) {
        await pump(
          tester,
          _FakeApi(config: {'customization_is_visible': off}),
          GuestCustomViewsScreen(key: ValueKey(off)),
        );
        for (final text in [
          'EXQUISITE SELECTION ONLY FOR DISCERNING FEW',
          'DESIGN\nYOUR\nDESTINY',
          'Experience the pinnacle of luxury.',
        ]) {
          expect(find.text(text), findsNothing, reason: '$off: $text');
        }
        expect(find.text('CUSTOM VIEWS'), findsOneWidget);
        expect(showcaseFiles(tester), ['living.jpg', 'untitled.webp']);
        // The page button stays, 40 under the header; the first picture is
        // 32 under it (custom_views_enquiry_test.dart covers no button).
        final header = tester.getBottomLeft(find.byType(AppBar)).dy;
        final button = tester.getRect(find.byType(CustomViewsCtaButton));
        expect(button.top - header, 40, reason: '$off');
        final first = tester.getTopLeft(find.byType(ShowcasePicture).first);
        expect(first.dy - button.bottom, 32, reason: '$off');
        expect(first.dx, 25);
      }
    });
  });

  group('customer Custom Views', () {
    testWidgets('no flat: the pictures follow the text, 32 below it', (
      tester,
    ) async {
      final api = _FakeApi();
      await pump(tester, api, const CustomViewsScreen());
      expect(find.text('OVERVIEW'), findsOneWidget);
      expect(find.text('OPENS AT ALLOTMENT'), findsNothing);
      expect(showcaseFiles(tester), ['living.jpg', 'untitled.webp']);
      final text = tester.getBottomLeft(
        find.text('Experience the pinnacle of luxury.'),
      );
      final first = tester.getTopLeft(find.byType(ShowcasePicture).first);
      expect(first.dx, 24);
      expect(first.dy - text.dy, 32);
      // No text is drawn on them.
      expect(find.text('LIVING ROOM'), findsNothing);
      expect(find.text('Living room'), findsNothing);
      expect(
        tester
            .widgetList<CachedNetworkImage>(find.byType(CachedNetworkImage))
            .where((i) => i.imageUrl.contains('/uploads/media/'))
            .every((i) => i.fit == BoxFit.cover),
        isTrue,
      );
    });

    testWidgets('no flat, text hidden: the pictures are under '
        '"Opens at allotment"', (tester) async {
      await pump(
        tester,
        _FakeApi(config: const {'customization_is_visible': false}),
        const CustomViewsScreen(),
      );
      expect(find.text('OVERVIEW'), findsNothing);
      expect(find.text('OPENS AT ALLOTMENT'), findsOneWidget);
      expect(showcaseFiles(tester), ['living.jpg', 'untitled.webp']);
      // The card itself (inside the gate's side margin).
      final card = find
          .descendant(
            of: find.byType(AllottedFlatGate),
            matching: find.byType(DecoratedBox),
          )
          .first;
      final first = tester.getTopLeft(find.byType(ShowcasePicture).first);
      expect(first.dy - tester.getBottomLeft(card).dy, 32);
      expect(first.dx, tester.getTopLeft(card).dx);
      expect(
        tester.getTopRight(find.byType(ShowcasePicture).first).dx,
        tester.getTopRight(card).dx,
      );
    });

    testWidgets('with an allotted flat there are no Showcase pictures', (
      tester,
    ) async {
      final api = _FakeApi(units: const [_booking]);
      await pump(tester, api, const CustomViewsScreen());
      expect(find.text('START CUSTOMISING'), findsOneWidget);
      expect(find.byType(ShowcasePicture), findsNothing);
      expect(api.showcaseCalls, 0);
    });

    testWidgets('pulling down reads the pictures again', (tester) async {
      final api = _FakeApi();
      await pump(tester, api, const CustomViewsScreen());
      expect(api.showcaseCalls, 1);
      await tester.fling(
        find.byType(SingleChildScrollView).first,
        const Offset(0, 400),
        1000,
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(api.showcaseCalls, 2);
      expect(showcaseFiles(tester), ['living.jpg', 'untitled.webp']);
    });
  });

  testWidgets('the signed-in role is sent with the request', (tester) async {
    String? sentRole;
    final api = _RoleApi((r) => sentRole = r);
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => _Customer(api)),
        ],
        child: const MaterialApp(
          home: Scaffold(body: CustomViewsShowcaseSection()),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(sentRole, 'customer');
  });
}

class _RoleApi extends _FakeApi {
  _RoleApi(this.onRole);
  final void Function(String) onRole;

  @override
  Future<Response> getContent(
    String type, {
    String role = 'guest',
    String? projectId,
  }) async {
    onRole(role);
    return super.getContent(type, role: role, projectId: projectId);
  }
}

class _Customer extends AuthNotifier {
  _Customer(super.api) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: {'_id': 'u1', 'role': 'customer'},
      bootstrapped: true,
    );
  }
}
