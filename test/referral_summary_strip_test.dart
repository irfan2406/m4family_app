import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_referral_active_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_referral_screen.dart';
import 'package:m4_mobile/presentation/screens/profile/points_history_screen.dart';
import 'package:m4_mobile/presentation/screens/profile/referral_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// REFERRAL & REWARDS > the summary strip (TOTAL | BOOKED | REWARDED |
/// POINTS) and POINT HISTORY's SEE MORE, customer and investor portals.
///
/// None of the four counts did anything when tapped. Now:
/// - customer: TOTAL / BOOKED / REWARDED switch the list on the same page
///   (ALL / BOOKED / REWARDED REFERRALS), the way the REFERRALS and CLOSED
///   tiles already switch it; a second tap turns it off;
/// - investor: they open `/investor/referral/all`, `/booked`, `/rewarded`,
///   the referral list page in that mode (REFERRALS and CLOSED already open
///   their own pages);
/// - POINTS opens the POINT HISTORY page in both portals.
/// POINT HISTORY has SEE MORE on the right of its title (was a SEE ALL
/// button under the list, shown only past 5 lines).
class _FakeApi extends ApiClient {
  _FakeApi({this.withHistory = true}) : super(baseUrl: 'http://localhost');

  final bool withHistory;

  Response _ok(dynamic data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getReferralDashboard() async => _ok({
    'walletBalance': 0,
    'activeReferrals': const [],
    'transactions': const [],
  });

  // One open, one booked and one rewarded referral, as /history sends them.
  @override
  Future<Response> getReferralHistory() async => _ok({
    'referrals': const [
      {'name': 'Open Person', 'project': 'SKAI', 'label': 'Referred'},
      {'name': 'Booked Person', 'project': 'SKAI', 'label': 'Booked'},
      {
        'name': 'Rewarded Person',
        'project': 'SKAI',
        'label': 'Rewarded',
        'phone': '6534568686',
      },
    ],
    'summary': const {'total': 3, 'booked': 1, 'rewarded': 1, 'points': 0},
  });

  @override
  Future<Response> getInvestorWallet() async => _ok({'balance': 0});

  @override
  Future<Response> getCurrentUser() async =>
      throw DioException(requestOptions: RequestOptions(path: '/me'));

  @override
  Future<Response> getRewardsCatalog() async => _ok(const []);

  @override
  Future<Response> getNotifications() async => _ok(const []);

  @override
  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    switch (path) {
      case '/api/rewards/wallet':
        return _ok({'availablePoints': 0});
      case '/api/rewards/transactions':
        return _ok([
          if (withHistory)
            {
              '_id': 't1',
              'type': 'CREDIT',
              'points': 1000,
              'reason': 'Referral reward',
              'createdAt': '2026-12-21T06:00:00.000Z',
            },
        ]);
    }
    return _ok(const []);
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

Widget _stub(String text) => Scaffold(body: Center(child: Text(text)));

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    // The sign-in helper reads secure storage on start; tests have none.
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  /// [stubPages] swaps the pages the strip opens for plain markers, so a
  /// test can see which one opened.
  Future<void> pump(
    WidgetTester tester, {
    required String role,
    required String initial,
    bool stubPages = false,
    bool withHistory = true,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 4000);
    addTearDown(tester.view.reset);
    final api = _FakeApi(withHistory: withHistory);
    GoRoute list(
      String path,
      InvestorReferralView view,
      String stub, {
      bool customer = false,
    }) => GoRoute(
      path: path,
      builder: (_, _) => stubPages
          ? _stub(stub)
          : InvestorReferralActiveScreen(view: view, customer: customer),
    );
    final router = GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(
          path: '/profile/referral',
          builder: (_, _) => const ReferralScreen(),
        ),
        list(
          '/profile/referral/all',
          InvestorReferralView.all,
          'CUSTOMER-ALL-STUB',
          customer: true,
        ),
        list(
          '/profile/referral/booked',
          InvestorReferralView.booked,
          'CUSTOMER-BOOKED-STUB',
          customer: true,
        ),
        list(
          '/profile/referral/rewarded',
          InvestorReferralView.rewarded,
          'CUSTOMER-REWARDED-STUB',
          customer: true,
        ),
        GoRoute(
          path: '/investor/referral',
          builder: (_, _) => const InvestorReferralScreen(),
        ),
        list(
          '/investor/referral/active',
          InvestorReferralView.active,
          'ACTIVE-STUB',
        ),
        list('/investor/referral/all', InvestorReferralView.all, 'ALL-STUB'),
        list(
          '/investor/referral/booked',
          InvestorReferralView.booked,
          'BOOKED-STUB',
        ),
        list(
          '/investor/referral/rewarded',
          InvestorReferralView.rewarded,
          'REWARDED-STUB',
        ),
        GoRoute(
          path: PointsHistoryScreen.customerPath,
          builder: (_, _) => _stub('CUSTOMER-POINTS-STUB'),
        ),
        GoRoute(
          path: PointsHistoryScreen.investorPath,
          builder: (_, _) => _stub('INVESTOR-POINTS-STUB'),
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
  }

  // The strip's POINTS is the last "POINTS" on the page (the first is the
  // POINTS stat tile above it, which is not changed).
  Finder stripPoints() => find.text('POINTS').last;

  group('customer', () {
    Future<void> tap(WidgetTester tester, Finder f) async {
      await tester.tap(f);
      await settle(tester);
    }

    Future<void> tapOpens(WidgetTester tester, Finder f, String stub) async {
      await pump(
        tester,
        role: 'customer',
        initial: '/profile/referral',
        stubPages: true,
      );
      expect(find.text(stub), findsNothing);
      await tap(tester, f);
      // Its own page, pushed on top: Back returns to the Referral page.
      expect(find.text(stub), findsOneWidget);
      expect(find.text('ACTIVE PIPELINE'), findsNothing);
    }

    testWidgets('TOTAL opens the all-referrals page', (tester) async {
      await tapOpens(tester, find.text('TOTAL'), 'CUSTOMER-ALL-STUB');
    });

    testWidgets('BOOKED opens the booked-referrals page', (tester) async {
      await tapOpens(tester, find.text('BOOKED'), 'CUSTOMER-BOOKED-STUB');
    });

    testWidgets('REWARDED opens the rewarded-referrals page', (tester) async {
      await tapOpens(tester, find.text('REWARDED'), 'CUSTOMER-REWARDED-STUB');
    });

    testWidgets('POINTS opens the POINT HISTORY page', (tester) async {
      await tapOpens(tester, stripPoints(), 'CUSTOMER-POINTS-STUB');
    });

    testWidgets('Back from a strip page returns to the Referral page', (
      tester,
    ) async {
      await pump(tester, role: 'customer', initial: '/profile/referral');

      await tap(tester, find.text('BOOKED'));
      expect(find.text('BOOKED REFERRALS'), findsOneWidget);
      await tap(tester, find.byIcon(LucideIcons.arrowLeft));
      expect(find.text('BOOKED REFERRALS'), findsNothing);
      expect(find.text('TOTAL'), findsOneWidget);
    });

    testWidgets('the customer pages list the right referrals', (tester) async {
      await pump(tester, role: 'customer', initial: '/profile/referral/all');
      expect(find.text('ALL REFERRALS'), findsOneWidget);
      expect(find.text('3 REFERRALS'), findsOneWidget);
      expect(find.text('Open Person'), findsOneWidget);
      expect(find.text('Booked Person'), findsOneWidget);
      expect(find.text('Rewarded Person'), findsOneWidget);
    });

    testWidgets('customer booked / rewarded pages filter', (tester) async {
      await pump(tester, role: 'customer', initial: '/profile/referral/booked');
      expect(find.text('BOOKED REFERRALS'), findsOneWidget);
      expect(find.text('Booked Person'), findsOneWidget);
      expect(find.text('Open Person'), findsNothing);
      expect(find.text('Rewarded Person'), findsNothing);
    });

    testWidgets('customer rewarded page filters', (tester) async {
      await pump(
        tester,
        role: 'customer',
        initial: '/profile/referral/rewarded',
      );
      expect(find.text('REWARDED REFERRALS'), findsOneWidget);
      expect(find.text('Rewarded Person'), findsOneWidget);
      expect(find.text('Open Person'), findsNothing);
      expect(find.text('Booked Person'), findsNothing);
    });

    testWidgets('the REFERRALS / CLOSED tiles still switch the list here', (
      tester,
    ) async {
      await pump(tester, role: 'customer', initial: '/profile/referral');
      await tap(tester, find.text('CLOSED'));
      expect(find.text('CLOSED REFERRALS'), findsOneWidget);
      expect(find.text('OPEN PERSON'), findsNothing);
    });

    testWidgets('SEE MORE beside POINT HISTORY opens the page', (tester) async {
      await pump(tester, role: 'customer', initial: '/profile/referral');

      expect(find.text('SEE MORE'), findsOneWidget);
      await tap(tester, find.text('SEE MORE'));
      expect(find.text('CUSTOMER-POINTS-STUB'), findsOneWidget);
    });

    testWidgets('no SEE MORE while there is no point history', (tester) async {
      await pump(
        tester,
        role: 'customer',
        initial: '/profile/referral',
        withHistory: false,
      );
      expect(find.text('NO RECENT HISTORY'), findsOneWidget);
      expect(find.text('SEE MORE'), findsNothing);
    });
  });

  group('investor', () {
    Future<void> tapOpens(WidgetTester tester, Finder f, String stub) async {
      await pump(
        tester,
        role: 'investor',
        initial: '/investor/referral',
        stubPages: true,
      );
      expect(find.text(stub), findsNothing);
      await tester.tap(f);
      await settle(tester);
      // Pushed on top, so Back returns to Referral & Rewards.
      expect(find.text(stub), findsOneWidget);
    }

    testWidgets('TOTAL opens the all-referrals page', (tester) async {
      await tapOpens(tester, find.text('TOTAL'), 'ALL-STUB');
    });

    testWidgets('BOOKED opens the booked-referrals page', (tester) async {
      await tapOpens(tester, find.text('BOOKED'), 'BOOKED-STUB');
    });

    testWidgets('REWARDED opens the rewarded-referrals page', (tester) async {
      await tapOpens(tester, find.text('REWARDED'), 'REWARDED-STUB');
    });

    testWidgets('POINTS opens the POINT HISTORY page', (tester) async {
      await tapOpens(tester, stripPoints(), 'INVESTOR-POINTS-STUB');
    });

    testWidgets('SEE MORE beside POINT HISTORY opens the page', (tester) async {
      await tapOpens(tester, find.text('SEE MORE'), 'INVESTOR-POINTS-STUB');
    });

    testWidgets('the all page lists every referral', (tester) async {
      await pump(tester, role: 'investor', initial: '/investor/referral/all');

      expect(find.text('ALL REFERRALS'), findsOneWidget);
      expect(find.text('3 REFERRALS'), findsOneWidget);
      expect(find.text('Open Person'), findsOneWidget);
      expect(find.text('Booked Person'), findsOneWidget);
      expect(find.text('Rewarded Person'), findsOneWidget);
      // No "PIPELINE STATUS" label on the cards; the phone number stays.
      expect(find.text('PIPELINE STATUS'), findsNothing);
      expect(find.text('6534568686'), findsOneWidget);
      // Labels stay exactly as the server sends them.
      expect(find.text('Referred'), findsOneWidget);
    });

    testWidgets('the booked page lists only booked referrals', (tester) async {
      await pump(
        tester,
        role: 'investor',
        initial: '/investor/referral/booked',
      );

      expect(find.text('BOOKED REFERRALS'), findsOneWidget);
      expect(find.text('1 REFERRAL'), findsOneWidget);
      expect(find.text('Booked Person'), findsOneWidget);
      expect(find.text('Open Person'), findsNothing);
      expect(find.text('Rewarded Person'), findsNothing);
    });

    testWidgets('the rewarded page lists only rewarded referrals', (
      tester,
    ) async {
      await pump(
        tester,
        role: 'investor',
        initial: '/investor/referral/rewarded',
      );

      expect(find.text('REWARDED REFERRALS'), findsOneWidget);
      expect(find.text('1 REFERRAL'), findsOneWidget);
      expect(find.text('Rewarded Person'), findsOneWidget);
      expect(find.text('Open Person'), findsNothing);
      expect(find.text('Booked Person'), findsNothing);
    });

    testWidgets('the active page still lists only open referrals', (
      tester,
    ) async {
      await pump(
        tester,
        role: 'investor',
        initial: '/investor/referral/active',
      );

      expect(find.text('ACTIVE REFERRALS'), findsOneWidget);
      expect(find.text('1 IN PIPELINE'), findsOneWidget);
      expect(find.text('Open Person'), findsOneWidget);
      expect(find.text('Booked Person'), findsNothing);
      expect(find.text('Rewarded Person'), findsNothing);
    });
  });
}
