import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/services/push_notifications.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_visits_screen.dart';
import 'package:m4_mobile/presentation/screens/notifications/notification_list_screen.dart';
import 'package:m4_mobile/presentation/widgets/push_notifications_scope.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The admin answers a commission request: the pop-up and the entry in the
/// Notifications list both open the Payment Tracker at that booking.
class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://localhost');

  final read = <String>[];
  final pages = <int>[];

  /// How many bookings the partner has; the server gives 5 by default and at
  /// most [cap] at once.
  int count = 5;
  int cap = 50;
  bool laterPagesFail = false;
  Completer<void>? holdPages;
  final approved = <int>{};

  Response _ok(dynamic data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  Map<String, dynamic> _booking(int i) => {
    '_id': 'b$i',
    'name': 'Client $i',
    'project': {'title': 'Tower $i'},
    'paymentProgress': 100,
    'isSanctioned': approved.contains(i),
  };

  @override
  Future<Response> getNotifications() async => _ok([
    {
      '_id': 'n1',
      'title': 'Commission approved',
      'message': 'Your commission was approved',
      'type': 'success',
      'read': false,
      'createdAt': '2026-12-16T05:00:00.000Z',
      'metadata': {'type': 'COMMISSION_APPROVED', 'bookingId': 'b5'},
    },
  ]);

  @override
  Future<Response> markNotificationAsRead(String id) async {
    read.add(id);
    return _ok(null);
  }

  @override
  Future<Response> getCpVisits({int page = 1, int limit = 10}) async =>
      _ok({'visits': const [], 'page': 1, 'totalPages': 1});

  Response _page(int page, int limit) => _ok({
    'bookings': [
      for (var i = (page - 1) * limit + 1; i <= page * limit; i++)
        if (i <= count) _booking(i),
    ],
    'page': page,
    'total': count,
    'totalPages': (count / limit).ceil(),
  });

  @override
  Future<Response> getCpBookings() async => _page(1, 5);

  @override
  Future<Response> getCpBookingsPage(int page, {int limit = 50}) async {
    pages.add(page);
    await holdPages?.future;
    if (laterPagesFail) throw Exception('offline');
    return _page(page, limit < cap ? limit : cap);
  }
}

class _FixedAuth extends AuthNotifier {
  _FixedAuth(super.api, String role) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: {'_id': 'u1', 'role': role},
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
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> pump(
    WidgetTester tester,
    _FakeApi api, {
    String role = 'cp',
    String initial = '/home',
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 900);
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(path: '/home', builder: (_, _) => const Scaffold()),
        GoRoute(
          path: '/notifications',
          builder: (_, _) => const NotificationListScreen(),
        ),
        // As in main.dart.
        GoRoute(
          path: '/cp/visits',
          builder: (_, s) => CpVisitsScreen(
            initialTab: s.uri.queryParameters['tab'] == 'payments'
                ? 'payments'
                : 'visits',
            bookingId: s.uri.queryParameters['bookingId'],
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => _FixedAuth(api, role)),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: (_, child) =>
              PushNotificationsScope(router: router, child: child!),
        ),
      ),
    );
    await settle(tester);
  }

  /// The outlined card, and nothing else, is [title]'s; and it is on screen.
  void expectShown(WidgetTester tester, String title) {
    final outlined = find.byWidgetPredicate((w) {
      final d = w is Container ? w.decoration : null;
      final b = d is BoxDecoration ? d.border : null;
      return b is Border && b.top.width == 2;
    });
    expect(outlined, findsOneWidget);
    expect(
      find.descendant(of: outlined, matching: find.text(title)),
      findsOneWidget,
    );
    final y = tester.getCenter(find.text(title)).dy;
    expect(y, inInclusiveRange(0, 900), reason: '$title is on screen');
  }

  for (final type in ['COMMISSION_APPROVED', 'COMMISSION_DECLINED']) {
    testWidgets('$type pop-up opens the tracker at its booking', (
      tester,
    ) async {
      final api = _FakeApi();
      await pump(tester, api);
      PushNotifications.debugTap({
        'type': type,
        'bookingId': 'b5',
        'notificationId': 'n1',
        'link': '/cp/visits',
        'audience': 'cp',
      });
      await settle(tester);
      expectShown(tester, 'TOWER 5');
      expect(api.pages, isEmpty);
    });
  }

  testWidgets('the Notifications list entry does the same, and is read', (
    tester,
  ) async {
    final api = _FakeApi();
    await pump(tester, api, initial: '/notifications');
    await tester.tap(find.text('COMMISSION APPROVED'));
    await settle(tester);
    expectShown(tester, 'TOWER 5');
    expect(api.read, ['n1']);
  });

  testWidgets('a booking on a later page is found', (tester) async {
    final api = _FakeApi()..count = 20;
    await pump(tester, api);
    PushNotifications.debugTap({
      'type': 'COMMISSION_APPROVED',
      'bookingId': 'b12',
    });
    await settle(tester);
    expectShown(tester, 'TOWER 12');
    expect(api.pages, [1]);
  });

  Set<String> towers(WidgetTester tester) => tester
      .widgetList<Text>(find.textContaining(RegExp(r'^TOWER \d+$')))
      .map((t) => t.data!)
      .toSet();
  Set<String> upTo(int n) => {for (var i = 1; i <= n; i++) 'TOWER $i'};
  const tracker = '/cp/visits?tab=payments';

  testWidgets('every booking is listed, once, in order', (tester) async {
    // The server may allow fewer at once than asked for.
    for (final (cap, pages) in [
      (50, [1]),
      (10, [1, 2, 3]),
    ]) {
      final api = _FakeApi()
        ..count = 23
        ..cap = cap;
      await pump(tester, api, initial: tracker);
      expect(towers(tester).toList(), upTo(23).toList());
      expect(find.text('TOWER 5'), findsOneWidget);
      expect(find.text('23 TOTAL'), findsOneWidget);
      expect(api.pages, pages);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('one page only: no further requests', (tester) async {
    final api = _FakeApi();
    await pump(tester, api, initial: tracker);
    expect(towers(tester), upTo(5));
    expect(api.pages, isEmpty);
  });

  testWidgets('the first page shows while the rest is loading', (tester) async {
    final api = _FakeApi()
      ..count = 12
      ..holdPages = Completer<void>();
    await pump(tester, api, initial: tracker);
    expect(towers(tester), upTo(5));
    api.holdPages!.complete();
    await settle(tester);
    expect(towers(tester), upTo(12));
  });

  testWidgets('a failed page takes nothing away, and is asked for again', (
    tester,
  ) async {
    final api = _FakeApi()
      ..count = 12
      ..laterPagesFail = true;
    await pump(tester, api, initial: tracker);
    expect(towers(tester), upTo(5));
    api.laterPagesFail = false;
    await tester.pump(const Duration(seconds: 15));
    await settle(tester);
    expect(towers(tester), upTo(12));
    api.laterPagesFail = true;
    await tester.pump(const Duration(seconds: 15));
    await settle(tester);
    expect(towers(tester), upTo(12));
  });

  testWidgets('an approval further down the list is noticed too', (
    tester,
  ) async {
    final api = _FakeApi()..count = 12;
    await pump(tester, api, initial: tracker);
    api.approved.add(11);
    await tester.pump(const Duration(seconds: 15));
    await settle(tester);
    expect(
      find.text('The admin approved your commission for Client 11.'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('no booking id, or it cannot be found: the plain tracker', (
    tester,
  ) async {
    for (final id in [null, 'gone']) {
      final api = _FakeApi()
        ..count = 10
        ..laterPagesFail = true;
      await pump(tester, api);
      PushNotifications.debugTap({
        'type': 'COMMISSION_DECLINED',
        'bookingId': ?id,
      });
      await settle(tester);
      expect(find.text('TOWER 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });
}
