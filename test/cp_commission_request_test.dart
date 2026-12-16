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

/// Partner > Performance Tracker > Payment Tracker: the bell that asks the
/// admin for the commission. It stayed live on a booking whose commission was
/// already approved, so the server refused and the app said only "Failed to
/// send notification".
class _FakeApi extends ApiClient {
  _FakeApi(this.booking) : super(baseUrl: 'http://localhost');

  Map<String, dynamic> booking;
  final sent = <String>[];
  int loads = 0;

  /// Holds back the next bookings answer, as a slow network would.
  Completer<void>? slowBookings;

  /// What the server answers to a request; null refuses with [refusal].
  Completer<void>? hold;
  String? refusal;

  Response _ok(dynamic data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getCpVisits({int page = 1, int limit = 10}) async =>
      _ok({'visits': const [], 'page': 1, 'totalPages': 1});

  @override
  Future<Response> getCpBookings() async {
    loads++;
    final answer = booking;
    await slowBookings?.future;
    return _ok({
      'bookings': [answer],
    });
  }

  @override
  Future<Response> notifyAdminForSettlement(String bookingId) async {
    sent.add(bookingId);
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
    return _ok({'commissionRequestedAt': '2026-12-15T12:00:00.000Z'});
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Map<String, dynamic> booking([Map<String, dynamic> extra = const {}]) => {
    '_id': 'b1',
    'name': 'Irfan',
    'project': {'title': 'Ocean View'},
    'paymentProgress': 100,
    'isSanctioned': false,
    ...extra,
  };

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<_FakeApi> open(WidgetTester tester, Map<String, dynamic> b) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.reset);
    final api = _FakeApi(b);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: const MaterialApp(home: CpVisitsScreen()),
      ),
    );
    await settle(tester);
    await tester.tap(find.text('PAYMENT TRACKER').first);
    await settle(tester);
    expect(find.text('OCEAN VIEW'), findsOneWidget);
    return api;
  }

  testWidgets('approved commission: a tick, and nothing to press', (
    tester,
  ) async {
    final api = await open(tester, booking({'isSanctioned': true}));
    expect(find.byIcon(LucideIcons.bellRing), findsNothing);
    expect(
      find.text('THE ADMIN APPROVED YOUR COMMISSION FOR THIS CLIENT'),
      findsOneWidget,
    );
    await tester.tap(find.byIcon(LucideIcons.checkCircle2));
    await settle(tester);
    expect(api.sent, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('ready: sends once, then shows as requested', (tester) async {
    final api = await open(tester, booking());
    expect(
      find.text('CLIENT PAYMENT IS 100% · ASK THE ADMIN FOR YOUR COMMISSION'),
      findsOneWidget,
    );
    api.hold = Completer<void>();
    final at = tester.getCenter(find.byIcon(LucideIcons.bellRing));
    await tester.tapAt(at);
    await tester.pump();
    // An impatient second tap while it is on its way.
    await tester.tapAt(at);
    await tester.pump();
    api.hold!.complete();
    await settle(tester);

    expect(api.sent, ['b1']);
    expect(
      find.text('Commission request sent. The admin has been notified.'),
      findsOneWidget,
    );
    expect(
      find.text('SENT ON 15 DEC 2026 · THE ADMIN HAS BEEN NOTIFIED'),
      findsOneWidget,
    );
    await tester.tapAt(at);
    await settle(tester);
    expect(api.sent, ['b1'], reason: 'already requested');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a refusal shows the reason and the latest state', (
    tester,
  ) async {
    final api = await open(tester, booking());
    final loads = api.loads;
    // Approved by the admin while this page was open.
    api
      ..refusal = 'Commission is already approved'
      ..booking = booking({'isSanctioned': true});
    await tester.tap(find.byIcon(LucideIcons.bellRing));
    await settle(tester);
    expect(find.text('Commission is already approved'), findsOneWidget);
    expect(find.text('Failed to send notification'), findsNothing);
    expect(api.loads, loads + 1);
    expect(find.text('SANCTIONED'), findsOneWidget);
    expect(find.byIcon(LucideIcons.bellRing), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('declined: may apply again', (tester) async {
    final api = await open(
      tester,
      booking({'commissionDeclinedAt': '2026-12-10T12:00:00.000Z'}),
    );
    expect(
      find.text(
        'YOUR LAST REQUEST WAS DECLINED ON 10 DEC 2026 · YOU CAN APPLY AGAIN',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byIcon(LucideIcons.bellRing));
    await settle(tester);
    expect(api.sent, ['b1']);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('payment not complete: closed, and says when it opens', (
    tester,
  ) async {
    final api = await open(tester, booking({'paymentProgress': 40}));
    expect(
      find.text("OPENS WHEN THE CLIENT'S PAYMENT REACHES 100% (NOW 40%)"),
      findsOneWidget,
    );
    await tester.tap(find.byIcon(LucideIcons.bellRing));
    await settle(tester);
    expect(api.sent, isEmpty);
  });

  testWidgets('the admin approves: the open card updates by itself', (
    tester,
  ) async {
    final api = await open(
      tester,
      booking({'commissionRequestedAt': '2026-12-15T12:00:00.000Z'}),
    );
    expect(find.byIcon(LucideIcons.bellRing), findsOneWidget);
    api.booking = booking({'isSanctioned': true});
    await tester.pump(const Duration(seconds: 15));
    await settle(tester);
    expect(
      find.text('The admin approved your commission for Irfan.'),
      findsOneWidget,
    );
    expect(find.text('SANCTIONED'), findsOneWidget);
    expect(find.byIcon(LucideIcons.bellRing), findsNothing);
    // Said once, not on every check.
    await tester.pump(const Duration(seconds: 16));
    await settle(tester);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('the admin declines: says so and the bell works again', (
    tester,
  ) async {
    final api = await open(
      tester,
      booking({'commissionRequestedAt': '2026-12-15T12:00:00.000Z'}),
    );
    api.booking = booking({'commissionDeclinedAt': '2026-12-15T13:00:00.000Z'});
    await tester.pump(const Duration(seconds: 15));
    await settle(tester);
    expect(
      find.text(
        'The admin declined your commission request for Irfan. '
        'You can apply again.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byIcon(LucideIcons.bellRing));
    await settle(tester);
    expect(api.sent, ['b1']);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a slow check cannot undo a request just sent', (tester) async {
    final api = await open(tester, booking());
    api.slowBookings = Completer<void>();
    await tester.pump(const Duration(seconds: 15)); // a check leaves...
    await tester.tap(find.byIcon(LucideIcons.bellRing));
    await settle(tester);
    expect(find.textContaining('SENT ON'), findsOneWidget);
    api.slowBookings!.complete(); // ...and answers with the older booking
    api.slowBookings = null;
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('SENT ON'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('no checks while the visits tab is open or the app is hidden', (
    tester,
  ) async {
    final api = await open(tester, booking());
    final loads = api.loads;
    await tester.tap(find.text('VISIT TRACKING').first);
    await tester.pump(const Duration(seconds: 31));
    expect(api.loads, loads);
    await tester.tap(find.text('PAYMENT TRACKER').first);
    await settle(tester);
    expect(api.loads, loads + 1);

    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump(const Duration(seconds: 31));
    expect(api.loads, loads + 1);
    for (final s in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await settle(tester);
    expect(api.loads, loads + 2, reason: 'checked again on coming back');
  });
}
