import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_visits_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Partner visits > UPDATE STATUS.
///
/// The toast printed the backend code: "Status updated to NOT_INTERESTED".
class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://localhost');

  String status = 'NEW';
  final List<String> sent = [];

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
        'visitDate': '2026-12-16T00:00:00.000Z',
        'visitType': 'Video Call',
        'status': status,
        'project': {'title': 'Ocean View'},
      },
    ],
    'page': 1,
    'totalPages': 1,
  });

  @override
  Future<Response> getCpBookings() async => _ok(const []);

  @override
  Future<Response> patchCpVisitStatus(String id, String status) async {
    sent.add(status);
    this.status = status;
    return _ok(const {});
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<_FakeApi> pump(WidgetTester tester, {String status = 'NEW'}) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 2400);
    addTearDown(tester.view.reset);
    final api = _FakeApi()..status = status;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: const MaterialApp(home: CpVisitsScreen()),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    return api;
  }

  for (final (option, code) in const [
    ('Not Interested', 'NOT_INTERESTED'),
    ('Interested', 'INTERESTED'),
  ]) {
    testWidgets('choosing $option says so in plain words', (tester) async {
      final api = await pump(tester);
      await tester.tap(find.text('UPDATE STATUS'));
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      await tester.tap(find.text(option).last);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }

      expect(find.text('Status updated to $option'), findsOneWidget);
      expect(find.textContaining('_'), findsNothing);
      // The backend still gets its own code.
      expect(api.sent, [code]);
      await tester.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('an unlisted status shows no underscore on its badge', (
    tester,
  ) async {
    await pump(tester, status: 'VISIT_DONE');
    expect(find.text('VISIT DONE'), findsOneWidget);
    expect(find.textContaining('_'), findsNothing);
  });
}
