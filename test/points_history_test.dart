import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/utils/points_history.dart';
import 'package:m4_mobile/data/models/notification_model.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_profile_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_referral_screen.dart';
import 'package:m4_mobile/presentation/screens/notifications/notification_list_screen.dart';
import 'package:m4_mobile/presentation/screens/profile/points_history_screen.dart';
import 'package:m4_mobile/presentation/screens/profile/profile_screen.dart';
import 'package:m4_mobile/presentation/screens/profile/referral_redeem_screen.dart';
import 'package:m4_mobile/presentation/screens/profile/referral_screen.dart';
import 'package:m4_mobile/presentation/widgets/points_history_tile.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Referral points (Dec 24):
/// * POINT HISTORY shows the latest 5 lines on the Referral page and every
///   line behind SEE ALL, on its own page (customer and investor).
/// * A redeemed reward reads as one line with its name, the points and the
///   admin's answer (from /api/rewards/redemptions). The investor history
///   never said what was redeemed.
/// * Points used (type DEBIT) show with a minus; the customer page showed
///   "+" for them.
/// * Redeeming uses POST /api/rewards/redeem {rewardId, points}, like the
///   website, so the admin gets a request to approve. The old address only
///   took the points.
/// * A points / redemption notification opens POINT HISTORY.
class _FakeApi extends ApiClient {
  _FakeApi({
    this.dashboardTxns = const [],
    this.rewardTxns = const [],
    this.redemptions = const [],
    this.catalog = const [],
    this.walletPoints,
    this.redeemAnswer,
    this.notification,
    this.failRewardTxns = false,
    this.failCatalog = false,
    this.catalogAfterRedeem,
  }) : super(baseUrl: 'http://localhost');

  /// The catalog once a redemption was sent (e.g. a new price).
  final List<dynamic>? catalogAfterRedeem;
  var catalogCalls = 0;

  /// GET /api/rewards/transactions fails (the dashboard's lines stand in).
  final bool failRewardTxns;

  /// GET /api/rewards/catalog fails.
  final bool failCatalog;

  final List<dynamic> dashboardTxns;
  final List<dynamic> rewardTxns;
  final List<dynamic> redemptions;
  final List<dynamic> catalog;
  final num? walletPoints;

  /// The redeem answer; null = success.
  final Response? redeemAnswer;
  final Map<String, dynamic>? notification;

  final posts = <String, dynamic>{};
  final read = <String>[];
  var oldRedeemCalls = 0;

  Response _ok(dynamic data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getReferralDashboard() async => _ok({
    'walletBalance': 900,
    'activeReferrals': const [],
    'transactions': dashboardTxns,
  });

  @override
  Future<Response> getReferralHistory() async =>
      _ok({'referrals': const [], 'summary': const {}});

  @override
  Future<Response> getInvestorWallet() async => _ok({'balance': 900});

  /// Profile pages then use the signed-in user.
  @override
  Future<Response> getCurrentUser() async =>
      throw DioException(requestOptions: RequestOptions(path: '/me'));

  @override
  Future<Response> getRewardsCatalog() async {
    catalogCalls++;
    if (catalogAfterRedeem != null &&
        posts.containsKey('/api/rewards/redeem')) {
      return _ok(catalogAfterRedeem);
    }
    if (failCatalog) {
      throw DioException(requestOptions: RequestOptions(path: '/catalog'));
    }
    return _ok(catalog);
  }

  @override
  Future<Response> redeemPoints(Map<String, dynamic> data) async {
    oldRedeemCalls++;
    return _ok(null);
  }

  @override
  Future<Response> getNotifications() async =>
      _ok([if (notification != null) notification]);

  @override
  Future<Response> markNotificationAsRead(String id) async {
    read.add(id);
    return _ok(null);
  }

  @override
  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    switch (path) {
      case '/api/rewards/transactions':
        if (failRewardTxns) {
          throw DioException(requestOptions: RequestOptions(path: path));
        }
        return _ok(rewardTxns);
      case '/api/rewards/redemptions':
        return _ok(redemptions);
      case '/api/rewards/wallet':
        if (walletPoints == null)
          throw DioException(requestOptions: RequestOptions(path: path));
        return _ok({'availablePoints': walletPoints});
    }
    return _ok(const []);
  }

  @override
  Future<Response> post(String path, dynamic data) async {
    posts[path] = data;
    if (path == '/api/rewards/redeem' && redeemAnswer != null) {
      throw DioException(
        requestOptions: RequestOptions(path: path),
        response: redeemAnswer,
      );
    }
    return _ok({'_id': 'rd-new'});
  }
}

class _UserAuth extends AuthNotifier {
  _UserAuth(super.api, Map<String, dynamic> user) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: user,
      bootstrapped: true,
    );
  }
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

Map<String, dynamic> _credit(int day, num points, {String reason = ''}) => {
  '_id': 't$day',
  'type': 'CREDIT',
  'points': points,
  'reason': reason,
  'createdAt': '2026-12-${day.toString().padLeft(2, '0')}T06:00:00.000Z',
};

/// That portal's POINT HISTORY page, on screen.
Finder _historyPage({required bool investor}) => find.byWidgetPredicate(
  (w) => w is PointsHistoryScreen && w.investor == investor,
);

const _voucher = {
  '_id': 'rw1',
  'title': 'Gift Voucher',
  'requiredPoints': 500,
  'stock': 4,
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

  group('building the history', () {
    test('type DEBIT is points used (minus); amounts from any key', () {
      final e = PointsHistory.build(
        transactions: [
          {'type': 'DEBIT', 'amount': 300, 'reference': 'Spa voucher'},
          {'type': 'CREDIT', 'pointsEarned': 1000},
        ],
      );
      expect(e[0].isDebit, true);
      expect(e[0].points, 300);
      expect(e[0].title, 'DEBIT - SPA VOUCHER');
      expect(e[1].isDebit, false);
      expect(e[1].points, 1000);
      expect(e[1].title, 'CREDIT');
    });

    test('a redemption and its points line are one line', () {
      final e = PointsHistory.build(
        transactions: [
          _credit(1, 1000),
          {
            'type': 'DEBIT',
            'points': 500,
            'referenceId': 'rd1',
            'createdAt': '2026-12-05T06:00:00.000Z',
          },
        ],
        redemptions: [
          {
            '_id': 'rd1',
            'rewardId': {'_id': 'rw1', 'title': 'Gift Voucher'},
            'pointsUsed': 500,
            'status': 'Pending',
            'createdAt': '2026-12-05T06:00:01.000Z',
          },
        ],
      );
      expect(e, hasLength(2));
      expect(e.first.title, 'REDEMPTION - GIFT VOUCHER');
      expect(e.first.isRedemption, true);
      expect(e.first.isDebit, true);
      expect(e.first.points, 500);
      expect(e.first.status, 'Pending');
      expect(e.first.tone, PointsTone.pending);
    });

    test('without a link: same points at the same moment pair up', () {
      final e = PointsHistory.build(
        transactions: [
          {
            'type': 'DEBIT',
            'points': 500,
            'createdAt': '2026-12-05T06:00:00.000Z',
          },
        ],
        redemptions: [
          {
            '_id': 'rd1',
            'rewardId': {'title': 'Gift Voucher'},
            'pointsUsed': 500,
            'status': 'Approved',
            'createdAt': '2026-12-05T06:01:00.000Z',
          },
        ],
      );
      expect(e, hasLength(1));
      expect(e.single.tone, PointsTone.approved);
    });

    test('hours apart they stay two lines', () {
      final e = PointsHistory.build(
        transactions: [
          {
            'type': 'DEBIT',
            'points': 500,
            'createdAt': '2026-12-05T06:00:00.000Z',
          },
        ],
        redemptions: [
          {
            '_id': 'rd1',
            'rewardId': {'title': 'Gift Voucher'},
            'pointsUsed': 500,
            'createdAt': '2026-12-05T09:00:00.000Z',
          },
        ],
      );
      expect(e, hasLength(2));
    });

    test('points given back after a refusal stay, naming the reward', () {
      final e = PointsHistory.build(
        transactions: [
          {
            'type': 'CREDIT',
            'points': 500,
            'referenceId': 'rd1',
            'reason': 'Refund',
            'createdAt': '2026-12-06T06:00:00.000Z',
          },
        ],
        redemptions: [
          {
            '_id': 'rd1',
            'rewardId': {'title': 'Gift Voucher'},
            'pointsUsed': 500,
            'status': 'Rejected',
            'adminRemarks': 'Out of stock this month',
            'createdAt': '2026-12-05T06:00:00.000Z',
          },
        ],
      );
      expect(e, hasLength(2));
      expect(e[0].title, 'CREDIT - GIFT VOUCHER');
      expect(e[0].note, 'Refund');
      expect(e[0].isDebit, false);
      expect(e[1].tone, PointsTone.rejected);
      expect(
        e[1].note,
        'Out of stock this month · Points returned to your wallet.',
      );
    });

    test('a bare id is hidden; the reason is used instead', () {
      final e = PointsHistory.build(
        transactions: [
          {
            'type': 'CREDIT',
            'points': 50,
            'reference': '66a0c0ffee0c0ffee0c0ffee',
            'reason': 'Diwali bonus',
          },
          {'type': 'CREDIT', 'points': 50, 'reference': 'REF-1', 'reason': 'X'},
        ],
      );
      expect(e[0].title, 'CREDIT - DIWALI BONUS');
      expect(e[0].note, '');
      expect(e[1].title, 'CREDIT - REF-1');
      expect(e[1].note, 'X');
    });

    test('newest first', () {
      final e = PointsHistory.build(
        transactions: [_credit(1, 1), _credit(9, 9), _credit(4, 4)],
      );
      expect(e.map((x) => x.points).toList(), [9, 4, 1]);
    });

    test('status words', () {
      expect(PointsHistory.toneOf('PENDING'), PointsTone.pending);
      expect(PointsHistory.toneOf('Approved'), PointsTone.approved);
      expect(PointsHistory.toneOf('completed'), PointsTone.approved);
      expect(PointsHistory.toneOf('REJECTED'), PointsTone.rejected);
      expect(PointsHistory.toneOf('cancelled'), PointsTone.rejected);
      expect(PointsHistory.toneOf(''), PointsTone.neutral);
    });

    test('lists inside an answer', () {
      expect(
        PointsHistory.listFrom({
          'data': [1, 2],
        }),
        [1, 2],
      );
      expect(
        PointsHistory.listFrom({
          'data': {
            'items': [3],
          },
        }),
        [3],
      );
      expect(PointsHistory.listFrom({'data': null}), isEmpty);
    });
  });

  group('points notifications', () {
    test('types', () {
      expect(NotificationModel.isPointsType('POINTS_AWARDED'), true);
      expect(NotificationModel.isPointsType('REDEMPTION_APPROVED'), true);
      expect(NotificationModel.isPointsType('REDEMPTION_REJECTED'), true);
      expect(NotificationModel.isPointsType('REFERRAL_REWARDED'), true);
      expect(NotificationModel.isPointsType('REFERRAL_CLOSED'), false);
      expect(NotificationModel.isPointsType('TICKET_REPLY'), false);
      expect(NotificationModel.isPointsType(null), false);
    });

    test('where they go, per portal (the routed pages)', () {
      expect(
        NotificationModel.pointsHistoryLocation('user'),
        PointsHistoryScreen.customerPath,
      );
      expect(
        NotificationModel.pointsHistoryLocation('investor'),
        PointsHistoryScreen.investorPath,
      );
      expect(NotificationModel.pointsHistoryLocation('cp'), isNull);
    });
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<GoRouter> pump(
    WidgetTester tester,
    _FakeApi api, {
    required String role,
    required String initial,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 4000);
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(
          path: '/notifications',
          builder: (_, _) => const NotificationListScreen(),
        ),
        GoRoute(
          path: '/profile/referral',
          builder: (_, _) => const ReferralScreen(),
        ),
        GoRoute(
          path: '/investor/referral',
          builder: (_, _) => const InvestorReferralScreen(),
        ),
        GoRoute(
          path: PointsHistoryScreen.customerPath,
          builder: (_, _) => const PointsHistoryScreen(investor: false),
        ),
        GoRoute(
          path: PointsHistoryScreen.investorPath,
          builder: (_, _) => const PointsHistoryScreen(investor: true),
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
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await settle(tester);
    return router;
  }

  // 7 points earned + 1 redeemed reward (its points line folds into it).
  final manyTxns = [
    for (var d = 1; d <= 7; d++) _credit(d, d * 100),
    {
      'type': 'DEBIT',
      'points': 500,
      'referenceId': 'rd1',
      'createdAt': '2026-12-10T06:00:00.000Z',
    },
  ];
  const pendingVoucher = [
    {
      '_id': 'rd1',
      'rewardId': {'_id': 'rw1', 'title': 'Gift Voucher'},
      'pointsUsed': 500,
      'status': 'Pending',
      'createdAt': '2026-12-10T06:00:00.000Z',
    },
  ];

  testWidgets('customer: latest 5 lines, SEE ALL opens every line', (
    tester,
  ) async {
    final api = _FakeApi(rewardTxns: manyTxns, redemptions: pendingVoucher);
    await pump(tester, api, role: 'user', initial: '/profile/referral');

    expect(find.byType(PointsHistoryTile), findsNWidgets(5));
    // Newest first: the redeemed reward, with its name and the answer.
    expect(find.text('REDEMPTION - GIFT VOUCHER'), findsOneWidget);
    expect(find.text('STATUS: PENDING'), findsOneWidget);
    expect(find.text('-500'), findsOneWidget);
    expect(find.text('+500'), findsOneWidget); // Dec 5 credit, not the debit

    final seeAll = find.text('SEE ALL HISTORY (8)');
    expect(seeAll, findsOneWidget);
    await tester.ensureVisible(seeAll);
    await tester.tap(seeAll);
    await settle(tester);

    expect(find.text('POINT HISTORY'), findsOneWidget);
    expect(find.byType(PointsHistoryTile), findsNWidgets(8));
    expect(find.text('+100'), findsOneWidget); // the oldest line
    tester.takeException();
  });

  testWidgets('customer: points used read minus (it showed "+")', (
    tester,
  ) async {
    final api = _FakeApi(
      rewardTxns: [
        {
          'type': 'DEBIT',
          'points': 300,
          'createdAt': '2026-12-03T06:00:00.000Z',
        },
      ],
    );
    await pump(tester, api, role: 'user', initial: '/profile/referral');
    expect(find.text('-300'), findsOneWidget);
    expect(find.text('+300'), findsNothing);
    expect(find.textContaining('SEE ALL'), findsNothing);
    tester.takeException();
  });

  testWidgets('investor: the history says what was redeemed and the answer', (
    tester,
  ) async {
    final api = _FakeApi(
      rewardTxns: [
        _credit(1, 1000, reason: 'Referral reward'),
        {
          'type': 'DEBIT',
          'points': 500,
          'referenceId': 'rd1',
          'createdAt': '2026-12-05T06:00:00.000Z',
        },
      ],
      redemptions: [
        {
          '_id': 'rd1',
          'rewardId': {'_id': 'rw1', 'title': 'Gift Voucher'},
          'pointsUsed': 500,
          'status': 'Approved',
          'adminRemarks': 'Sent to your email',
          'createdAt': '2026-12-05T06:00:00.000Z',
        },
      ],
    );
    await pump(tester, api, role: 'investor', initial: '/investor/referral');

    expect(find.byType(PointsHistoryTile), findsNWidgets(2));
    expect(find.text('REDEMPTION - GIFT VOUCHER'), findsOneWidget);
    expect(find.text('STATUS: APPROVED'), findsOneWidget);
    expect(find.text('Sent to your email'), findsOneWidget);
    expect(find.text('CREDIT - REFERRAL REWARD'), findsOneWidget);
    expect(find.textContaining('SEE ALL'), findsNothing);
    tester.takeException();
  });

  testWidgets('investor: SEE ALL opens the investor page', (tester) async {
    final api = _FakeApi(
      rewardTxns: [for (var d = 1; d <= 6; d++) _credit(d, d * 10)],
    );
    await pump(tester, api, role: 'investor', initial: '/investor/referral');
    final seeAll = find.text('SEE ALL HISTORY (6)');
    await tester.ensureVisible(seeAll);
    await tester.tap(seeAll);
    await settle(tester);
    expect(find.text('POINT HISTORY'), findsOneWidget);
    expect(find.byType(PointsHistoryTile), findsNWidgets(6));
    tester.takeException();
  });

  group('notification taps', () {
    Map<String, dynamic> item(
      String type, [
      Map<String, dynamic> more = const {},
    ]) => {
      '_id': 'n1',
      'title': 'Points',
      'message': 'Something about your points',
      'type': 'success',
      'read': false,
      'createdAt': '2026-12-22T05:00:00.000Z',
      'metadata': {'type': type, ...more},
    };

    // The live server's metadata (backend, 24 Dec 2026): values are text.
    testWidgets('customer: redemption rejected → POINT HISTORY', (
      tester,
    ) async {
      final api = _FakeApi(
        notification: item('REDEMPTION_REJECTED', {
          'redemptionId': 'rd1',
          'rewardTitle': 'Gift Voucher',
          'points': '500',
          'pointsReturned': '500',
        }),
      );
      await pump(tester, api, role: 'user', initial: '/notifications');
      await tester.tap(find.text('POINTS'));
      await settle(tester);
      expect(_historyPage(investor: false), findsOneWidget);
      expect(api.read, ['n1']);
      tester.takeException();
    });

    testWidgets('investor: points for a referral → POINT HISTORY', (
      tester,
    ) async {
      final api = _FakeApi(
        notification: item('POINTS_AWARDED', {
          'points': '250',
          'referralId': 'ref9',
        }),
      );
      await pump(tester, api, role: 'investor', initial: '/notifications');
      await tester.tap(find.text('POINTS'));
      await settle(tester);
      expect(_historyPage(investor: true), findsOneWidget);
      tester.takeException();
    });

    testWidgets('customer: points given → POINT HISTORY, marked read', (
      tester,
    ) async {
      final api = _FakeApi(notification: item('POINTS_AWARDED'));
      await pump(tester, api, role: 'user', initial: '/notifications');
      await tester.tap(find.text('POINTS'));
      await settle(tester);
      expect(_historyPage(investor: false), findsOneWidget);
      expect(api.read, ['n1']);
      tester.takeException();
    });

    testWidgets('investor: redemption approved → POINT HISTORY', (
      tester,
    ) async {
      final api = _FakeApi(notification: item('REDEMPTION_APPROVED'));
      await pump(tester, api, role: 'investor', initial: '/notifications');
      await tester.tap(find.text('POINTS'));
      await settle(tester);
      expect(_historyPage(investor: true), findsOneWidget);
      expect(api.read, ['n1']);
      tester.takeException();
    });
  });

  group('redeeming', () {
    Future<List<Object?>> pumpRedeem(WidgetTester tester, _FakeApi api) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 1600);
      addTearDown(tester.view.reset);
      final results = <Object?>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiClientProvider.overrideWithValue(api)],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    results.add(
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              const ReferralRedeemScreen(walletBalance: 900),
                        ),
                      ),
                    );
                  },
                  child: const Text('OPEN'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('OPEN'));
      await settle(tester);
      return results;
    }

    testWidgets('sends POST /api/rewards/redeem like the website', (
      tester,
    ) async {
      final api = _FakeApi(catalog: [_voucher], walletPoints: 1200);
      final results = await pumpRedeem(tester, api);

      // The reward wallet's own balance.
      expect(find.text('1200'), findsOneWidget);
      await tester.tap(find.text('Gift Voucher'));
      await tester.pump();
      await tester.tap(find.text('CONFIRM REDEMPTION'));
      await settle(tester);

      expect(api.posts['/api/rewards/redeem'], {
        'rewardId': 'rw1',
        'points': 500,
      });
      expect(api.oldRedeemCalls, 0);
      expect(results, [true]); // closed: the Referral page reloads
      expect(
        find.text('Request for Gift Voucher sent for approval.'),
        findsOneWidget,
      );
      tester.takeException();
    });

    testWidgets('a new price: the server says so, the list is read again', (
      tester,
    ) async {
      final repriced = {..._voucher, 'requiredPoints': 1000};
      final api = _FakeApi(
        catalog: [_voucher],
        catalogAfterRedeem: [repriced],
        walletPoints: 1200,
        redeemAnswer: Response(
          requestOptions: RequestOptions(path: '/api/rewards/redeem'),
          statusCode: 400,
          data: {
            'status': false,
            'message':
                'This reward costs 1,000 points. Please open the list again '
                'and retry.',
          },
        ),
      );
      final results = await pumpRedeem(tester, api);
      expect(api.catalogCalls, 1);
      await tester.tap(find.text('Gift Voucher'));
      await tester.pump();
      await tester.tap(find.text('CONFIRM REDEMPTION'));
      await settle(tester);
      expect(
        find.text(
          'This reward costs 1,000 points. Please open the list again and '
          'retry.',
        ),
        findsOneWidget,
      );
      expect(results, isEmpty); // still on the redeem page
      expect(api.catalogCalls, 2);
      expect(find.textContaining('1000'), findsWidgets);
      // Still chosen: confirming again sends the new price.
      await tester.tap(find.text('CONFIRM REDEMPTION'));
      await settle(tester);
      expect(api.posts['/api/rewards/redeem'], {
        'rewardId': 'rw1',
        'points': 1000,
      });
      tester.takeException();
    });

    testWidgets('not enough points: says so, sends nothing', (tester) async {
      final api = _FakeApi(catalog: [_voucher], walletPoints: 100);
      await pumpRedeem(tester, api);
      await tester.tap(find.text('Gift Voucher'));
      await tester.pump();
      await tester.tap(find.text('CONFIRM REDEMPTION'));
      await tester.pump();
      expect(
        find.text('Insufficient points balance in your wallet'),
        findsOneWidget,
      );
      expect(api.posts, isEmpty);
      tester.takeException();
    });

    testWidgets("a refusal shows the server's reason", (tester) async {
      final api = _FakeApi(
        catalog: [_voucher],
        walletPoints: 1200,
        redeemAnswer: Response(
          requestOptions: RequestOptions(path: '/api/rewards/redeem'),
          statusCode: 400,
          data: {
            'status': false,
            'message': 'This reward is currently out of stock.',
          },
        ),
      );
      final results = await pumpRedeem(tester, api);
      await tester.tap(find.text('Gift Voucher'));
      await tester.pump();
      await tester.tap(find.text('CONFIRM REDEMPTION'));
      await settle(tester);
      expect(
        find.text('This reward is currently out of stock.'),
        findsOneWidget,
      );
      expect(results, isEmpty); // still on the redeem page
      tester.takeException();
    });

    testWidgets('no rewards: the website line, no made-up options', (
      tester,
    ) async {
      final api = _FakeApi(walletPoints: 1200);
      await pumpRedeem(tester, api);
      expect(
        find.text('No physical catalog items available at the moment.'),
        findsOneWidget,
      );
      expect(find.text('M4 WALLET CREDIT'), findsNothing);
      tester.takeException();
    });
  });

  /// Backend answers, 24 Dec 2026: statuses PENDING / APPROVED / REJECTED /
  /// DELIVERED / FULFILLED, points come back after REJECTED; the dashboard
  /// has only the latest 10 lines (full list: /api/rewards/transactions);
  /// POINTS = /api/rewards/wallet availablePoints, never loyaltyPoints; only
  /// real catalog reward ids can be redeemed.
  group('backend answers (24 Dec)', () {
    test('availablePoints is read from the wallet answer', () {
      num? read(Object? body) => PointsHistory.availablePointsFrom(body);
      expect(
        read({
          'status': true,
          'data': {'availablePoints': 1200},
        }),
        1200,
      );
      final whole = read({
        'status': true,
        'data': {'availablePoints': 1200.0},
      });
      expect(whole, 1200);
      expect(whole, isA<int>());
      expect(
        read({
          'status': true,
          'data': {'availablePoints': '750'},
        }),
        750,
      );
      expect(
        read({
          'status': false,
          'data': {'availablePoints': 5},
        }),
        isNull,
      );
      expect(
        read({
          'status': true,
          'data': {'loyaltyPoints': 5},
        }),
        isNull,
      );
      expect(read(null), isNull);
    });

    test('the five redemption statuses, and a refusal gives points back', () {
      Map<String, dynamic> red(String id, String status, [String? remarks]) => {
        '_id': id,
        'rewardId': {'_id': 'rw1', 'title': 'Spa'},
        'pointsUsed': 200,
        'status': status,
        'adminRemarks': ?remarks,
        'createdAt': '2026-12-0${id.substring(1)}T06:00:00.000Z',
      };
      final e = PointsHistory.build(
        transactions: const [],
        redemptions: [
          red('r1', 'PENDING'),
          red('r2', 'APPROVED'),
          red('r3', 'REJECTED'),
          red('r4', 'DELIVERED'),
          red('r5', 'FULFILLED'),
          red('r6', 'REJECTED', 'Out of stock'),
        ],
      );
      final byStatus = {for (final x in e) '${x.status}${x.note}': x};
      expect(byStatus['PENDING']!.tone, PointsTone.pending);
      expect(byStatus['APPROVED']!.tone, PointsTone.approved);
      expect(byStatus['DELIVERED']!.tone, PointsTone.approved);
      expect(byStatus['FULFILLED']!.tone, PointsTone.approved);
      final refused = e.where((x) => x.status == 'REJECTED').toList();
      expect(refused.map((x) => x.tone).toSet(), {PointsTone.rejected});
      expect(refused.map((x) => x.note), [
        'Out of stock · Points returned to your wallet.',
        'Points returned to your wallet.',
      ]);
      // Only refusals say so.
      expect(
        e.where((x) => x.note.contains('returned')).length,
        refused.length,
      );
    });

    testWidgets('customer: the history is /api/rewards/transactions, not the '
        "dashboard's latest 10", (tester) async {
      final api = _FakeApi(
        dashboardTxns: [for (var d = 3; d <= 12; d++) _credit(d, d * 10)],
        rewardTxns: [for (var d = 1; d <= 12; d++) _credit(d, d * 10)],
      );
      await pump(tester, api, role: 'user', initial: '/profile/referral');
      final seeAll = find.text('SEE ALL HISTORY (12)');
      expect(seeAll, findsOneWidget);
      await tester.ensureVisible(seeAll);
      await tester.tap(seeAll);
      await settle(tester);
      expect(_historyPage(investor: false), findsOneWidget);
      expect(find.byType(PointsHistoryTile), findsNWidgets(12));
      expect(find.text('+10'), findsOneWidget); // older than the latest 10
      tester.takeException();
    });

    testWidgets("customer: if that fails, the dashboard's lines are shown", (
      tester,
    ) async {
      final api = _FakeApi(
        dashboardTxns: [for (var d = 1; d <= 7; d++) _credit(d, d * 10)],
        failRewardTxns: true,
      );
      await pump(tester, api, role: 'user', initial: '/profile/referral');
      final seeAll = find.text('SEE ALL HISTORY (7)');
      expect(seeAll, findsOneWidget);
      await tester.ensureVisible(seeAll);
      await tester.tap(seeAll);
      await settle(tester);
      expect(find.byType(PointsHistoryTile), findsNWidgets(7));
      tester.takeException();
    });

    testWidgets('customer: POINTS is the reward wallet (dashboard says 900)', (
      tester,
    ) async {
      final api = _FakeApi(walletPoints: 1200);
      await pump(tester, api, role: 'user', initial: '/profile/referral');
      // The balance card and the summary strip.
      expect(find.text('1,200'), findsNWidgets(2));
      expect(find.text('900'), findsNothing);
      tester.takeException();
    });

    testWidgets("customer: the dashboard's figure while the wallet can't be "
        'read', (tester) async {
      final api = _FakeApi();
      await pump(tester, api, role: 'user', initial: '/profile/referral');
      expect(find.text('900'), findsNWidgets(2));
      tester.takeException();
    });

    testWidgets('investor: POINTS is the reward wallet (investor wallet says '
        '900)', (tester) async {
      final api = _FakeApi(walletPoints: 1200);
      await pump(tester, api, role: 'investor', initial: '/investor/referral');
      expect(find.text('1200'), findsWidgets);
      expect(find.text('900'), findsNothing);
      tester.takeException();
    });

    Future<void> pumpProfile(
      WidgetTester tester,
      _FakeApi api,
      Widget screen,
      Map<String, dynamic> user,
    ) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(411, 2000);
      addTearDown(tester.view.reset);
      // A fresh ProviderScope (and signed-in user) each time.
      await tester.pumpWidget(const SizedBox());
      final router = GoRouter(
        routes: [GoRoute(path: '/', builder: (_, _) => screen)],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiClientProvider.overrideWithValue(api),
            authProvider.overrideWith((ref) => _UserAuth(api, user)),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await settle(tester);
    }

    const customer = {
      '_id': 'u1',
      'role': 'user',
      'fullName': 'Test Customer',
      'rewardWalletBalance': 300,
      'loyaltyPoints': 50,
    };
    const investor = {
      '_id': 'u2',
      'role': 'investor',
      'fullName': 'Test Investor',
      'loyaltyPoints': 50,
    };

    testWidgets('customer profile: POINTS = the reward wallet', (tester) async {
      await pumpProfile(
        tester,
        _FakeApi(walletPoints: 1200),
        const ProfileScreen(),
        customer,
      );
      expect(find.text('1,200'), findsOneWidget);
      expect(find.text('300'), findsNothing);
      expect(find.text('50'), findsNothing);
      tester.takeException();
    });

    testWidgets('customer profile: never loyaltyPoints, even without the '
        'wallet', (tester) async {
      await pumpProfile(tester, _FakeApi(), const ProfileScreen(), customer);
      expect(find.text('300'), findsOneWidget); // rewardWalletBalance
      expect(find.text('50'), findsNothing);
      await pumpProfile(tester, _FakeApi(), const ProfileScreen(), {
        ...customer,
        'rewardWalletBalance': null,
      });
      expect(find.text('50'), findsNothing);
      expect(find.text('—'), findsOneWidget);
      tester.takeException();
    });

    testWidgets('investor profile: POINTS = the reward wallet, never '
        'loyaltyPoints', (tester) async {
      await pumpProfile(
        tester,
        _FakeApi(walletPoints: 1200),
        const InvestorProfileScreen(),
        investor,
      );
      expect(find.text('1200'), findsOneWidget);
      expect(find.text('50'), findsNothing);
      await pumpProfile(
        tester,
        _FakeApi(),
        const InvestorProfileScreen(),
        investor,
      );
      expect(find.text('50'), findsNothing);
      expect(find.text('—'), findsOneWidget);
      tester.takeException();
    });

    group('redeem page', () {
      Future<void> open(WidgetTester tester, _FakeApi api) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 1600);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [apiClientProvider.overrideWithValue(api)],
            child: const MaterialApp(
              home: ReferralRedeemScreen(walletBalance: 900),
            ),
          ),
        );
        await settle(tester);
      }

      testWidgets('catalog failed: no built-in options, nothing to send', (
        tester,
      ) async {
        final api = _FakeApi(walletPoints: 1200, failCatalog: true);
        await open(tester, api);
        expect(
          find.text(
            "Couldn't load the rewards. Please check your internet and "
            'try again.',
          ),
          findsOneWidget,
        );
        for (final old in [
          'M4 WALLET CREDIT',
          'BOOKING DISCOUNT',
          'SHOPPING VOUCHERS',
          'PRIORITY CONCIERGE',
        ]) {
          expect(find.text(old), findsNothing, reason: old);
        }
        await tester.tap(find.text('CONFIRM REDEMPTION'));
        await settle(tester);
        expect(api.posts, isEmpty);
        tester.takeException();
      });

      testWidgets('a catalog entry without a reward id is not offered', (
        tester,
      ) async {
        final api = _FakeApi(
          walletPoints: 1200,
          catalog: [
            _voucher,
            {'title': 'Mystery Box', 'requiredPoints': 100},
          ],
        );
        await open(tester, api);
        expect(find.text('Gift Voucher'), findsOneWidget);
        expect(find.text('Mystery Box'), findsNothing);
        tester.takeException();
      });
    });
  });
}
