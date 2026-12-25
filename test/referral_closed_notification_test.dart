import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/data/models/notification_model.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/notifications/notification_list_screen.dart';
import 'package:m4_mobile/presentation/screens/profile/referral_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Backend Dec 22 (e6910f1): "Your referral has booked" (REFERRAL_CLOSED)
/// goes to whoever referred a lead that was closed. Tapping it, in the
/// Notifications list too, opens that portal's closed referrals. And the CV
/// upload sends the applicant's name first, so the server can name the file.
class _FakeApi extends ApiClient {
  _FakeApi(this.notification) : super(baseUrl: 'http://localhost');

  final Map<String, dynamic> notification;
  final read = <String>[];

  Response _ok(dynamic data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getNotifications() async => _ok([notification]);

  @override
  Future<Response> markNotificationAsRead(String id) async {
    read.add(id);
    return _ok(null);
  }

  @override
  Future<Response> getReferralDashboard() async => _ok({
    'walletBalance': 0,
    'activeReferrals': const [],
    'transactions': const [],
  });

  // The Referral page's POINT HISTORY also lists redemptions; none here.
  @override
  Future<Response> getRedemptions() async => _ok(const []);

  // The reward wallet and the full points list: refused at once, so the
  // page keeps the dashboard's figures (a real request would hang later
  // tests in this file).
  @override
  Future<Response> getRewardsWallet() async =>
      throw DioException(requestOptions: RequestOptions(path: '/wallet'));

  @override
  Future<Response> getRewardTransactions() async =>
      throw DioException(requestOptions: RequestOptions(path: '/transactions'));

  @override
  Future<Response> getReferralHistory() async => _ok({
    'referrals': [
      {
        '_id': 'r1',
        'name': 'Booked Friend',
        'status': 'Booked',
        'createdAt': '2026-12-20T05:00:00.000Z',
      },
      {
        '_id': 'r2',
        'name': 'Open Friend',
        'status': 'Referred',
        'createdAt': '2026-12-21T05:00:00.000Z',
      },
    ],
    'summary': {'total': 2, 'booked': 1, 'rewarded': 0, 'points': 0},
  });
}

class _FixedAuth extends AuthNotifier {
  _FixedAuth(super.api, String role) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: {'_id': 'u1', 'role': role, 'referralCode': 'M4-TEST'},
      bootstrapped: true,
    );
  }
}

/// Records what the upload sends, without a server.
class _Recorder implements HttpClientAdapter {
  RequestOptions? last;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    last = options;
    // Read the body, as a server would (this also closes the file).
    await requestStream?.drain<void>();
    return ResponseBody.fromString(
      '{"status":true,"data":{"resumeUrl":"/uploads/cv.pdf"}}',
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _closedItem = {
  '_id': 'n1',
  'title': 'Your referral has booked',
  'message': 'A lead you referred has booked.',
  'type': 'success',
  'read': false,
  'createdAt': '2026-12-22T05:00:00.000Z',
  'metadata': {'type': 'REFERRAL_CLOSED', 'referralId': 'r1', 'leadId': 'l1'},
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
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<GoRouter> pump(
    WidgetTester tester,
    _FakeApi api, {
    required String role,
    String initial = '/notifications',
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 1400);
    addTearDown(tester.view.reset);
    Widget page(GoRouterState s) =>
        Scaffold(body: Text('page ${s.uri.path}'));
    final router = GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(
          path: '/notifications',
          builder: (_, _) => const NotificationListScreen(),
        ),
        GoRoute(path: '/investor/referral/closed', builder: (_, s) => page(s)),
        // As in main.dart.
        GoRoute(
          path: '/profile/referral',
          builder: (_, s) => ReferralScreen(
            initialFilter: s.uri.queryParameters['filter'],
          ),
        ),
        GoRoute(
          path: '/referral/closed',
          redirect: (_, _) => '/profile/referral?filter=closed',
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
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await settle(tester);
    return router;
  }

  group('where a referral-closed message goes', () {
    test('per portal', () {
      expect(
        NotificationModel.referralClosedLocation('user'),
        '/profile/referral?filter=closed',
      );
      expect(
        NotificationModel.referralClosedLocation('investor'),
        '/investor/referral/closed',
      );
      expect(NotificationModel.referralClosedLocation('cp'), isNull);
    });

    test('by type or by the website link', () {
      expect(NotificationModel.isReferralClosed(type: 'REFERRAL_CLOSED'), true);
      expect(
        NotificationModel.isReferralClosed(link: '/referral/closed'),
        true,
      );
      expect(
        NotificationModel.isReferralClosed(link: '/investor/referral/closed'),
        true,
      );
      expect(NotificationModel.isReferralClosed(type: 'TICKET_REPLY'), false);
      expect(NotificationModel.isReferralClosed(link: '/referral'), false);
    });
  });

  testWidgets('investor: the list entry opens Closed Referrals, and is read', (
    tester,
  ) async {
    final api = _FakeApi(_closedItem);
    await pump(tester, api, role: 'investor');
    await tester.tap(find.text('YOUR REFERRAL HAS BOOKED'));
    await settle(tester);
    expect(find.text('page /investor/referral/closed'), findsOneWidget);
    expect(api.read, ['n1']);
  });

  testWidgets('customer: the list entry opens Referral on CLOSED', (
    tester,
  ) async {
    final api = _FakeApi(_closedItem);
    await pump(tester, api, role: 'user');
    await tester.tap(find.text('YOUR REFERRAL HAS BOOKED'));
    await settle(tester);
    expect(find.text('CLOSED REFERRALS'), findsOneWidget);
    expect(find.text('ACTIVE PIPELINE'), findsNothing);
    expect(api.read, ['n1']);
    tester.takeException();
  });

  testWidgets('a list entry with only the website link works too', (
    tester,
  ) async {
    final api = _FakeApi({
      ..._closedItem,
      'metadata': const {},
      'link': '/investor/referral/closed',
    });
    await pump(tester, api, role: 'investor');
    await tester.tap(find.text('YOUR REFERRAL HAS BOOKED'));
    await settle(tester);
    expect(find.text('page /investor/referral/closed'), findsOneWidget);
  });

  testWidgets("the website's /referral/closed address opens Referral on CLOSED", (
    tester,
  ) async {
    final api = _FakeApi(_closedItem);
    await pump(tester, api, role: 'user', initial: '/referral/closed');
    expect(find.text('CLOSED REFERRALS'), findsOneWidget);
    tester.takeException();
  });

  testWidgets('the Referral page opened normally is unchanged', (
    tester,
  ) async {
    final api = _FakeApi(_closedItem);
    await pump(tester, api, role: 'user', initial: '/profile/referral');
    expect(find.text('ACTIVE PIPELINE'), findsOneWidget);
    expect(find.text('CLOSED REFERRALS'), findsNothing);
    tester.takeException();
  });

  group('CV upload', () {
    late File cv;
    setUp(() {
      cv = File('${Directory.systemTemp.path}/m4_test_cv.pdf')
        ..writeAsBytesSync([37, 80, 68, 70]);
    });
    tearDown(() {
      if (cv.existsSync()) cv.deleteSync();
    });

    test('sends the full name before the file', () async {
      final rec = _Recorder();
      final api = ApiClient(baseUrl: 'http://localhost')
        ..dio.httpClientAdapter = rec;
      await api.uploadResume(cv.path, '1000045678.pdf', fullName: ' Hari Shah ');
      final form = rec.last!.data as FormData;
      expect(form.fields.map((e) => e.key).toList(), ['fullName']);
      expect(form.fields.single.value, 'Hari Shah');
      expect(form.files.single.key, 'resume');
      expect(form.files.single.value.filename, '1000045678.pdf');
    });

    test('no name: only the file, as before', () async {
      final rec = _Recorder();
      final api = ApiClient(baseUrl: 'http://localhost')
        ..dio.httpClientAdapter = rec;
      await api.uploadResume(cv.path, 'cv.pdf');
      final form = rec.last!.data as FormData;
      expect(form.fields, isEmpty);
      expect(form.files.single.key, 'resume');
    });
  });
}
