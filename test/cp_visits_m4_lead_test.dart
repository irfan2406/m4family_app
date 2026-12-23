import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_visits_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The 3-month rule (backend audit point 5): a lead whose status does not
/// change for 3 months becomes an M4 lead. GET /api/cp/visits sends
/// partnerUntil, m4Lead and m4LeadSince; the card says so, as the website
/// does, and an M4 lead has no status button.
class _FakeApi extends ApiClient {
  _FakeApi(this.visit) : super(baseUrl: 'http://localhost');

  final Map<String, dynamic> visit;

  Response _ok(dynamic data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getCpVisits({int page = 1, int limit = 10}) async => _ok({
    'visits': [
      {
        '_id': '6b0000000000000000000001',
        'clientName': 'Test Client',
        'clientPhone': '9000000000',
        'visitDate': '2026-09-16T00:00:00.000Z',
        ...visit,
      },
    ],
    'page': 1,
    'totalPages': 1,
  });

  @override
  Future<Response> getCpBookings() async => _ok(const []);
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> open(
    WidgetTester t,
    Map<String, dynamic> visit, {
    double width = 800,
    bool dark = false,
  }) async {
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = Size(width, 2400);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_FakeApi(visit))],
        child: MaterialApp(
          theme: dark ? M4Theme.darkTheme : M4Theme.lightTheme,
          home: const CpVisitsScreen(),
        ),
      ),
    );
    await settle(t);
  }

  final button = find.text('UPDATE STATUS');
  final yours = find.textContaining('Yours until');
  final m4Since = find.textContaining('M4 lead');

  testWidgets('partnerUntil: "Yours until <date>" and the status button', (
    t,
  ) async {
    await open(t, {
      'status': 'INTERESTED',
      'partnerUntil': '2027-03-16T06:00:00.000Z',
    });
    expect(
      find.text(
        "Yours until 16 Mar 2027. If its status doesn't change by then, it "
        'becomes an M4 lead.',
      ),
      findsOneWidget,
    );
    expect(find.text('M4 LEAD'), findsNothing);
    expect(button, findsOneWidget);
  });

  testWidgets('m4Lead: "M4 lead since <date>", badge, no status button', (
    t,
  ) async {
    await open(t, {
      'status': 'INTERESTED',
      'partnerUntil': '2026-12-16T06:00:00.000Z',
      'm4Lead': true,
      'm4LeadSince': '2026-12-16T06:00:00.000Z',
    });
    expect(
      find.text(
        "M4 lead since 16 Dec 2026: its status didn't change for 3 months, "
        'so the M4 team handles this client now. It stays in your history.',
      ),
      findsOneWidget,
    );
    expect(find.text('M4 LEAD'), findsOneWidget);
    expect(yours, findsNothing);
    expect(button, findsNothing);
    // Still listed, with its own status.
    expect(find.text('INTERESTED'), findsOneWidget);
    expect(find.text('TEST CLIENT'), findsWidgets);
  });

  testWidgets('a closed M4 lead has no VIEW BOOKING either (website)', (
    t,
  ) async {
    await open(t, {'status': 'CLOSED', 'm4Lead': true});
    expect(find.text('VIEW BOOKING'), findsNothing);
    expect(button, findsNothing);
  });

  testWidgets('neither field: the card is as before', (t) async {
    await open(t, {'status': 'NEW'});
    expect(yours, findsNothing);
    expect(m4Since, findsNothing);
    expect(find.text('M4 LEAD'), findsNothing);
    expect(button, findsOneWidget);
  });

  testWidgets('m4Lead other than true is not an M4 lead', (t) async {
    await open(t, {'status': 'NEW', 'm4Lead': false, 'm4LeadSince': null});
    expect(find.text('M4 LEAD'), findsNothing);
    expect(button, findsOneWidget);
  });

  for (final dark in [false, true]) {
    testWidgets('fits a 320dp phone (${dark ? 'dark' : 'light'})', (t) async {
      await open(
        t,
        {
          'status': 'NOT_INTERESTED',
          'm4Lead': true,
          'm4LeadSince': '2026-12-16T06:00:00.000Z',
        },
        width: 320,
        dark: dark,
      );
      expect(t.takeException(), isNull);
      expect(find.text('M4 LEAD'), findsOneWidget);
    });
  }
}
