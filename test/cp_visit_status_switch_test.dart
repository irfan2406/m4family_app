import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_visits_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Partner visits > UPDATE STATUS, by the backend's rule of Dec 16: a partner
/// may switch between Interested and Not interested as often as needed, until
/// the deal is closed. Before, the choice could be made only once.
class _FakeApi extends ApiClient {
  _FakeApi(this.visit) : super(baseUrl: 'http://localhost');

  final Map<String, dynamic> visit;
  final List<String> sent = [];
  int loads = 0;

  /// Set to make the server refuse, as it does with a 400.
  String? refusal;

  /// Set to keep an update waiting.
  Completer<void>? hold;

  Response _ok(dynamic data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getCpVisits({int page = 1, int limit = 10}) async {
    loads++;
    return _ok({
      'visits': [
        {
          '_id': '6b0000000000000000000001',
          'clientName': 'Test Client',
          'clientPhone': '9000000000',
          'visitDate': '2026-12-16T00:00:00.000Z',
          ...visit,
        },
      ],
      'page': 1,
      'totalPages': 1,
    });
  }

  @override
  Future<Response> getCpBookings() async => _ok(const []);

  @override
  Future<Response> patchCpVisitStatus(String id, String status) async {
    sent.add(status);
    await hold?.future;
    if (refusal != null) {
      final options = RequestOptions(path: '/');
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: options,
          statusCode: 400,
          data: {'status': false, 'message': refusal},
        ),
      );
    }
    visit['status'] = status;
    return _ok(const {});
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final button = find.text('UPDATE STATUS');

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
  }

  Future<_FakeApi> open(WidgetTester t, Map<String, dynamic> visit) async {
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = const Size(800, 2400);
    addTearDown(t.view.reset);
    final api = _FakeApi({...visit});
    await t.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: const MaterialApp(home: CpVisitsScreen()),
      ),
    );
    await settle(t);
    return api;
  }

  Future<void> choose(WidgetTester t, String option) async {
    await t.tap(button);
    await settle(t);
    await t.tap(find.text(option).last);
    await settle(t);
  }

  testWidgets('the status can be switched again and again', (t) async {
    final api = await open(t, {'status': 'NEW'});
    await choose(t, 'Interested');
    expect(find.text('INTERESTED'), findsOneWidget);
    await choose(t, 'Not Interested');
    expect(find.text('NOT INTERESTED'), findsOneWidget);
    await choose(t, 'Interested');
    expect(find.text('INTERESTED'), findsOneWidget);
    expect(button, findsOneWidget);
    expect(api.sent, ['INTERESTED', 'NOT_INTERESTED', 'INTERESTED']);
    await t.pump(const Duration(seconds: 15));
  });

  testWidgets('both options show, the current one is checked and is not sent '
      'again', (t) async {
    final api = await open(t, {'status': 'INTERESTED'});
    await t.tap(button);
    await settle(t);
    expect(find.text('Interested'), findsOneWidget);
    expect(find.text('Not Interested'), findsOneWidget);
    expect(find.byIcon(LucideIcons.check), findsOneWidget);
    await t.tap(find.text('Interested'));
    await settle(t);
    expect(api.sent, isEmpty);
  });

  for (final visit in const [
    {'status': 'CLOSED'},
    {'status': 'INTERESTED', 'closed': true},
    {'status': 'INTERESTED', 'leadStatus': 'CLOSED'},
  ]) {
    testWidgets('a closed deal has no status button: $visit', (t) async {
      await open(t, visit);
      expect(button, findsNothing);
      expect(find.text('CLOSED / BOOKING'), findsOneWidget);
      expect(find.text('VIEW BOOKING'), findsOneWidget);
    });
  }

  testWidgets("a refusal shows the server's message and reloads the card", (
    t,
  ) async {
    final api = await open(t, {'status': 'INTERESTED'});
    const message = 'This deal is closed. Its status can no longer change.';
    api.refusal = message;
    final before = api.loads;
    // Closed by the admin since this page was opened.
    api.visit['status'] = 'CLOSED';
    await choose(t, 'Not Interested');
    expect(find.text(message), findsOneWidget);
    expect(api.loads, before + 1);
    expect(button, findsNothing);
    expect(find.text('CLOSED / BOOKING'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('a second change waits for the first', (t) async {
    final api = await open(t, {'status': 'NEW'});
    api.hold = Completer<void>();
    await choose(t, 'Interested');
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await t.tap(button, warnIfMissed: false);
    await settle(t);
    expect(find.text('Not Interested'), findsNothing);
    api.hold!.complete();
    await settle(t);
    expect(api.sent, ['INTERESTED']);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('on a narrow phone the button stays inside the card and works', (
    t,
  ) async {
    final api = await open(t, {'status': 'NOT_INTERESTED'});
    t.view.physicalSize = const Size(320, 2400);
    await settle(t);
    t.takeException(); // other rows, in the wide test font
    final card = t.getRect(button);
    expect(card.right, lessThanOrEqualTo(320 - 40));
    await choose(t, 'Interested');
    t.takeException();
    expect(api.sent, ['INTERESTED']);
    await t.pump(const Duration(seconds: 5));
  });
}
