import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/allotted_units_provider.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/custom_views_provider.dart';
import 'package:m4_mobile/presentation/screens/custom_views/my_custom_views_screen.dart';

/// My Custom Views › MANAGE SELECTION opens the wizard with the flat's saved
/// choices ticked, as the website does. It used to open with nothing ticked
/// (Living Room 0/2…) even for a flat whose choices were approved, so saving
/// from there could replace them with an incomplete set (found Dec 24, 2026).
class _FakeApi extends ApiClient {
  _FakeApi({required this.units, required this.history})
    : super(baseUrl: 'http://api.example.com');

  final List<Map<String, dynamic>> units;
  List<Map<String, dynamic>> history;
  int historyReads = 0;

  Response _ok(Object? data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getMyUnits() async => _ok(units);

  @override
  Future<Response> getMyCustomViews() async {
    historyReads++;
    return _ok(history);
  }

  @override
  Future<Response> getPublicConfig() async => _ok(const {});

  @override
  Future<Response> getSystemConfig() async => _ok(const {});
}

Map<String, dynamic> _flat(String bookingId, String unit, String status) => {
  'type': 'Booking',
  'bookingId': bookingId,
  'customizationId': 'cv-$unit',
  'projectId': 'p1',
  'projectName': 'Clédor',
  'unitNumber': unit,
  'config': '1 BHK',
  'customizationStatus': status,
  'modificationCount': 1,
  'submissionsAllowed': 3,
};

const _a = '0000000047fbb351'; // flat 906, nothing saved
const _b = '0000000047fbb7f4'; // flat 1201, approved choices

Map<String, dynamic> _record(
  String bookingId,
  Map<String, dynamic> selections, {
  String space = 'Living Room, Bedroom',
}) => {
  '_id': 'rec-$bookingId',
  'project': {'_id': 'p1', 'title': 'Clédor'},
  'bookingId': bookingId,
  'status': 'Approved',
  'space': space,
  'selections': selections,
  'createdAt': '2026-12-24T10:00:00.000Z',
};

const _approved = {
  'Living Room': {
    'tiles': {'_id': 'o4', 'name': 'Tiles', 'code': '004'},
    'wall-colors': {'_id': 'o201', 'name': 'Colors', 'code': '201'},
  },
  'Bedroom': {
    'tiles': {'_id': 'o3', 'name': 'Tiles', 'code': '003'},
  },
};

void main() {
  group('savedSelectionsForFlat', () {
    test("the flat's own record, with its rooms", () {
      final sel = savedSelectionsForFlat([
        _record(_a, const {
          'Kitchen': {'x': 1},
        }),
        _record(_b, _approved),
      ], _flat(_b, '1201', 'APPROVED'))!;
      expect(sel['Living Room'], _approved['Living Room']);
      expect(sel['Bedroom'], _approved['Bedroom']);
      expect(sel['Kitchen'], isNull, reason: "the other flat's choices");
      expect(sel['space'], 'Living Room, Bedroom');
      expect(sel['spaces'], ['Living Room', 'Bedroom']);
    });

    test('an allotted flat (allocationId)', () {
      final flat = {
        'type': 'Allocation',
        'allocationId': '00000000000000000000a110',
        'projectId': 'p1',
      };
      final sel = savedSelectionsForFlat([
        {'allocationId': '00000000000000000000a110', 'selections': _approved},
      ], flat);
      expect(sel?['Bedroom'], _approved['Bedroom']);
    });

    test('an older record with no flat id: same property only', () {
      final old = {
        'project': {'_id': 'p1'},
        'selections': _approved,
      };
      expect(
        savedSelectionsForFlat([old], _flat(_b, '1201', 'APPROVED')),
        isNotNull,
      );
      final other = {
        'project': {'_id': 'p2'},
        'selections': _approved,
      };
      expect(
        savedSelectionsForFlat([other], _flat(_b, '1201', 'APPROVED')),
        isNull,
      );
    });

    test('nothing saved, or not a list: null', () {
      expect(savedSelectionsForFlat(const [], _flat(_a, '906', 'X')), isNull);
      expect(savedSelectionsForFlat(null, _flat(_a, '906', 'X')), isNull);
      expect(
        savedSelectionsForFlat([
          {'bookingId': _a, 'selections': 'bad'},
        ], _flat(_a, '906', 'X')),
        isNull,
      );
    });
  });

  group('MANAGE SELECTION', () {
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

    ProviderContainer container(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));

    Future<void> open(WidgetTester tester, _FakeApi api) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(411, 2400);
      addTearDown(tester.view.reset);
      final router = GoRouter(
        initialLocation: '/my',
        routes: [
          GoRoute(path: '/', builder: (_, _) => const SizedBox()),
          GoRoute(path: '/my', builder: (_, _) => const MyCustomViewsScreen()),
          GoRoute(
            path: '/custom-views',
            builder: (_, _) => const Scaffold(body: Text('THE WIZARD')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiClientProvider.overrideWithValue(api)],
          child: MaterialApp.router(
            theme: M4Theme.lightTheme,
            routerConfig: router,
          ),
        ),
      );
      await settle(tester);
      tester.takeException();
    }

    /// Taps the MANAGE SELECTION button of the card for [unit].
    Future<void> manage(WidgetTester tester, String unit) async {
      final card = find.ancestor(
        of: find.text(unit),
        matching: find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == '_UnitCard',
        ),
      );
      final button = find.descendant(
        of: card,
        matching: find.text('MANAGE SELECTION'),
      );
      await tester.ensureVisible(button);
      await settle(tester);
      await tester.tap(button);
      await settle(tester);
    }

    testWidgets('an approved flat opens with its saved choices ticked', (
      tester,
    ) async {
      final api = _FakeApi(
        units: [_flat(_a, '906', 'SUBMITTED'), _flat(_b, '1201', 'APPROVED')],
        history: [_record(_b, _approved)],
      );
      await open(tester, api);
      await manage(tester, '1201');
      final c = container(tester);
      expect(c.read(customViewsBookingIdProvider), _b);
      final sel = c.read(customViewsSelectionsProvider);
      expect(sel['Living Room'], _approved['Living Room']);
      expect(sel['Bedroom'], _approved['Bedroom']);
    });

    testWidgets('a flat with nothing saved opens empty', (tester) async {
      final api = _FakeApi(
        units: [_flat(_a, '906', 'SUBMITTED'), _flat(_b, '1201', 'APPROVED')],
        history: [_record(_b, _approved)],
      );
      await open(tester, api);
      await manage(tester, '906');
      final c = container(tester);
      expect(c.read(customViewsBookingIdProvider), _a);
      expect(c.read(customViewsSelectionsProvider), isEmpty);
    });

    testWidgets('the choices are read fresh at the tap', (tester) async {
      final api = _FakeApi(
        units: [_flat(_b, '1201', 'APPROVED')],
        history: [_record(_b, _approved)],
      );
      await open(tester, api);
      final readsAtOpen = api.historyReads;
      // Saved again elsewhere after this page loaded.
      api.history = [
        _record(_b, const {
          'Kitchen': {
            'tiles': {'_id': 'o9', 'name': 'Tiles'},
          },
        }, space: 'Kitchen'),
      ];
      await manage(tester, '1201');
      expect(api.historyReads, readsAtOpen + 1);
      final sel = container(tester).read(customViewsSelectionsProvider);
      expect(sel['Kitchen'], isNotNull);
      expect(sel['Living Room'], isNull);
      expect(sel['spaces'], ['Kitchen']);
    });
  });
}
