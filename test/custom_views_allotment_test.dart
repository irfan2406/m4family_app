import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/allotted_units_provider.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/custom_views_provider.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';
import 'package:m4_mobile/presentation/screens/custom_views/allotted_flat_gate.dart';
import 'package:m4_mobile/presentation/screens/custom_views/custom_views_screen.dart';

/// Custom Views is for allotted flats only (backend spec, 3 Dec 2026, and the
/// website). The wizard used to offer every property to a customer with no
/// allotted flat.
class _FakeApi extends ApiClient {
  _FakeApi(this.units, {this.saved = const []})
    : super(baseUrl: 'http://localhost');

  List<Map<String, dynamic>> units;
  List<Map<String, dynamic>> saved;
  bool failUnits = false;
  Map<String, dynamic> config = const {};
  final List<Map<String, dynamic>> submitted = [];

  Response _ok(Object? data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getMyUnits() async {
    if (failUnits) throw Exception('offline');
    return _ok(units);
  }

  @override
  Future<Response> getMyCustomViews() async => _ok(saved);

  @override
  Future<Response> getPublicConfig() async => _ok({
    'customization_cta_text': 'Start Customising',
    'customization_description': 'Bespoke finishes for your home.',
    ...config,
  });

  @override
  Future<Response> getCustomizationOptions({String? projectId}) async =>
      _ok(const []);

  @override
  Future<Response> getCustomViewsConfig(
    String projectId,
    String config,
  ) async => _ok(null);

  @override
  Future<Response> submitCustomViews(Map<String, dynamic> data) async {
    submitted.add(data);
    return _ok(null);
  }
}

const _booking = {
  'type': 'Booking',
  'bookingId': 'b1',
  'projectId': 'p1',
  'projectName': 'Skai',
  'unitNumber': 'A-101',
  'config': '2 TYPE 2',
  'tower': 'A',
  'customizationStatus': 'NOT_STARTED',
};

/// The server sends an allocation's id under `bookingId` too.
const _allocation = {
  'type': 'Allocation',
  'bookingId': 'a9',
  'projectId': 'p2',
  'projectName': 'Clédor',
  'unitNumber': 'B-202',
  'config': '650',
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

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<ProviderContainer> pump(
    WidgetTester tester,
    _FakeApi api, {
    double width = 411,
    bool dark = false,
    List<Override> overrides = const [],
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = Size(width, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          projectsProvider.overrideWith(
            (ref) async => const [
              {'_id': 'p1', 'title': 'Skai'},
              {'_id': 'p2', 'title': 'Clédor'},
              {'_id': 'p3', 'title': 'Ocean View'},
            ],
          ),
          ...overrides,
        ],
        child: MaterialApp(
          theme: dark ? M4Theme.darkTheme : M4Theme.lightTheme,
          home: const CustomViewsScreen(),
        ),
      ),
    );
    await settle(tester);
    return ProviderScope.containerOf(
      tester.element(find.byType(CustomViewsScreen)),
    );
  }

  void expectWizardClosed() {
    for (final text in [
      'START CUSTOMISING',
      'PROPERTY SELECTION',
      'PROPERTY &\nUNIT',
      'UNIT CONFIGURATION',
      'ALLOTTED',
      'CHOOSE\nMATERIALS',
      'NEXT STEP',
      'CONFIRM SELECTIONS',
      'SKAI',
      'OCEAN VIEW',
    ]) {
      expect(find.text(text), findsNothing, reason: text);
    }
  }

  /// Without a flat the page is only its picture and text.
  void expectPictureAndTextOnly(WidgetTester tester) {
    expect(find.text('OVERVIEW'), findsOneWidget);
    expect(find.text('Bespoke finishes for your home.'), findsOneWidget);
    for (final text in ['OVERVIEW', 'Bespoke finishes for your home.']) {
      expect(tester.getTopLeft(find.text(text)).dx, 24, reason: text);
    }
    expect(find.byType(Image), findsWidgets);
    expect(find.byType(AllottedFlatGate), findsNothing);
    expect(find.text('OPENS AT ALLOTMENT'), findsNothing);
    expectWizardClosed();
  }

  for (final width in [320.0, 360.0, 411.0]) {
    for (final dark in [false, true]) {
      testWidgets(
        'no allotted flat, ${width.toInt()}dp ${dark ? 'dark' : 'light'}: '
        'nothing can be picked',
        (tester) async {
          await pump(tester, _FakeApi([]), width: width, dark: dark);
          expectPictureAndTextOnly(tester);
        },
      );
    }
  }

  testWidgets('an id left over from another user or flat opens nothing', (
    tester,
  ) async {
    await pump(
      tester,
      _FakeApi([]),
      overrides: [
        customViewsBookingIdProvider.overrideWith((ref) => 'old'),
        customViewsProjectProvider.overrideWith((ref) => 'p1'),
        customViewsStepProvider.overrideWith((ref) => 2),
      ],
    );
    expectPictureAndTextOnly(tester);
  });

  testWidgets('a saved draft does not open the wizard without a flat', (
    tester,
  ) async {
    await pump(
      tester,
      _FakeApi(
        [],
        saved: [
          {
            'project': 'p1',
            'selections': {'space': 'Kitchen'},
          },
        ],
      ),
    );
    expectPictureAndTextOnly(tester);
  });

  testWidgets('one flat opens by itself, locked to its own property', (
    tester,
  ) async {
    final c = await pump(
      tester,
      _FakeApi(
        [_booking],
        saved: [
          {
            'bookingId': {'_id': 'other'},
            'project': 'p1',
            'selections': {'Kitchen/x': 'WRONG'},
          },
          {
            'bookingId': {'_id': 'b1'},
            'project': 'p1',
            'space': 'Kitchen, Hall',
            'selections': {'Kitchen/x': 'OAK'},
          },
        ],
      ),
    );
    expect(c.read(customViewsAccessProvider), CustomViewsAccess.open);
    expect(c.read(customViewsProjectProvider), 'p1');
    expect(c.read(customViewsUnitProvider), '2 TYPE 2');
    expect(c.read(customViewsUnitNumberProvider), 'A-101');
    // What was saved for this flat comes back, not another flat's.
    expect(c.read(customViewsSelectionsProvider), {
      'Kitchen/x': 'OAK',
      'space': 'Kitchen, Hall',
      'spaces': ['Kitchen', 'Hall'],
    });
    expect(find.text('ALLOTTED'), findsOneWidget);
    expect(find.text('NEXT STEP'), findsOneWidget);
    // No way back to a property list, by the step icon or a BACK button.
    expect(find.text('BACK'), findsNothing);
    expect(find.text('CHANGE FLAT'), findsNothing);
    await tester.tap(find.text('ALLOTTED'), warnIfMissed: false);
    await settle(tester);
    expect(find.text('PROPERTY SELECTION'), findsNothing);
    expect(find.text('NEXT STEP'), findsOneWidget);
  });

  testWidgets('several flats: only those are offered, and one can be changed', (
    tester,
  ) async {
    final c = await pump(tester, _FakeApi([_booking, _allocation]));
    expect(find.text('CHOOSE YOUR FLAT'), findsOneWidget);
    expect(find.text('SKAI · UNIT A-101'), findsOneWidget);
    expect(find.text('CLÉDOR · UNIT B-202'), findsOneWidget);
    expect(find.text('2 TYPE 2 · Tower A'), findsOneWidget);
    expect(find.textContaining('OCEAN VIEW'), findsNothing);
    expect(find.text('NEXT STEP'), findsNothing);

    await tester.tap(find.text('CLÉDOR · UNIT B-202'));
    await settle(tester);
    expect(c.read(customViewsAllocationIdProvider), 'a9');
    expect(c.read(customViewsBookingIdProvider), isNull);
    expect(c.read(customViewsProjectProvider), 'p2');
    expect(find.text('NEXT STEP'), findsOneWidget);

    await tester.tap(find.text('CHANGE FLAT'));
    await settle(tester);
    expect(find.text('CHOOSE YOUR FLAT'), findsOneWidget);

    await tester.tap(find.text('SKAI · UNIT A-101'));
    await settle(tester);
    expect(c.read(customViewsBookingIdProvider), 'b1');
    expect(c.read(customViewsAllocationIdProvider), isNull);
    expect(c.read(customViewsProjectProvider), 'p1');
  });

  testWidgets('investor: no CHANGE FLAT, the ← arrow goes back instead', (
    tester,
  ) async {
    // Investors open a flat from My Custom Views; the arrow at the top
    // returns there, so the extra CHANGE FLAT link is not shown to them.
    final api = _FakeApi([_booking, _allocation]);
    await pump(
      tester,
      api,
      overrides: [authProvider.overrideWith((ref) => _Investor(api))],
    );
    await tester.tap(find.text('CLÉDOR · UNIT B-202'));
    await settle(tester);
    expect(find.text('NEXT STEP'), findsOneWidget);
    expect(find.text('CHANGE FLAT'), findsNothing);
    // On the last step BACK is still there.
    await tester.tap(find.text('NEXT STEP'));
    await settle(tester);
    expect(find.text('CONFIRM SELECTIONS'), findsOneWidget);
    expect(find.text('BACK'), findsOneWidget);
    await tester.tap(find.text('BACK'));
    await settle(tester);
    expect(find.text('NEXT STEP'), findsOneWidget);
    expect(find.text('CHANGE FLAT'), findsNothing);
  });

  testWidgets('an allocation is saved with its allocationId', (tester) async {
    final api = _FakeApi([_allocation]);
    final c = await pump(tester, api);
    await tester.tap(find.text('NEXT STEP'));
    await settle(tester);
    // Nothing is sent without at least one material (website rule).
    c.read(customViewsSelectionsProvider.notifier).state = {
      'Living Room': {
        'c1': {'_id': 'o1', 'name': 'Tiles'},
      },
    };
    await tester.pump();
    await tester.tap(find.text('CONFIRM SELECTIONS'));
    await settle(tester);
    // It asks first.
    await tester.tap(find.text('YES, CONFIRM'));
    await settle(tester);
    expect(api.submitted.single['allocationId'], 'a9');
    expect(api.submitted.single.containsKey('bookingId'), isFalse);
    expect(api.submitted.single['project'], 'p2');
    expect(api.submitted.single['unitType'], '650');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a flat past its limit stays closed and says why', (
    tester,
  ) async {
    await pump(
      tester,
      _FakeApi([
        {
          ..._booking,
          'customizationStatus': 'SUBMITTED',
          'modificationCount': 2,
        },
      ]),
    );
    expect(find.text('CHOOSE YOUR FLAT'), findsOneWidget);
    await tester.tap(find.text('SKAI · UNIT A-101'));
    await settle(tester);
    expect(find.text('Revision Limit Reached'), findsOneWidget);
    expect(find.text('2 of 2'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    // There is no history tab on this page.
    expect(find.text('VIEW HISTORY'), findsNothing);
    await tester.tap(find.text('OK, GOT IT'));
    await settle(tester);
    expect(find.text('Revision Limit Reached'), findsNothing);
    expect(find.text('CHOOSE YOUR FLAT'), findsOneWidget);
    expect(find.text('NEXT STEP'), findsNothing);
  });

  testWidgets('a failed load is not reported as "no unit", and retries', (
    tester,
  ) async {
    final api = _FakeApi([_booking])..failUnits = true;
    await pump(tester, api);
    expect(find.text('COULD NOT LOAD'), findsOneWidget);
    expect(find.text('OPENS AT ALLOTMENT'), findsNothing);
    expectWizardClosed();

    api.failUnits = false;
    await tester.tap(find.text('TRY AGAIN'));
    await settle(tester);
    expect(find.text('NEXT STEP'), findsOneWidget);
  });

  testWidgets('pulling down shows a new allotment, or closes a removed one', (
    tester,
  ) async {
    final api = _FakeApi([]);
    await pump(tester, api);
    expectPictureAndTextOnly(tester);

    Future<void> refresh() async {
      await tester.fling(
        find.byType(SingleChildScrollView).first,
        const Offset(0, 1000),
        1000,
      );
      await settle(tester);
    }

    api.units = [_booking];
    await refresh();
    expect(find.text('NEXT STEP'), findsOneWidget);

    api.units = [];
    await refresh();
    expectPictureAndTextOnly(tester);
  });

  testWidgets('the page button is there with a flat', (tester) async {
    await pump(tester, _FakeApi([_booking]));
    expect(find.text('START CUSTOMISING'), findsOneWidget);
    await tester.tap(find.text('START CUSTOMISING'));
    await settle(tester);
    expect(find.text('NEXT STEP'), findsOneWidget);
  });

  testWidgets('with the picture and text hidden by the admin, the card says '
      'why the page is empty', (tester) async {
    await pump(
      tester,
      _FakeApi([])..config = const {'customization_is_visible': false},
    );
    expect(find.text('OVERVIEW'), findsNothing);
    expect(find.text('OPENS AT ALLOTMENT'), findsOneWidget);
    expectWizardClosed();
  });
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
