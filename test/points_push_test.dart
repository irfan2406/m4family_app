import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/services/push_notifications.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/rewards_wallet_provider.dart';
import 'package:m4_mobile/presentation/widgets/push_notifications_scope.dart';

/// Backend, 24 Dec 2026: points and redemption pushes are live. Their data
/// (all values text):
/// * POINTS_AWARDED: points, referralId when the points are for a referral;
/// * REDEMPTION_APPROVED: redemptionId, rewardTitle, points;
/// * REDEMPTION_REJECTED: the same plus pointsReturned.
/// A tap opens that portal's POINT HISTORY; one arriving while the app is
/// open refreshes the reward wallet balance.
class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://localhost');

  int walletReads = 0;

  Response _ok(Object? data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getNotifications() async => _ok(const []);

  @override
  Future<Response> getRewardsWallet() async {
    walletReads++;
    return _ok({'availablePoints': 1000 + walletReads});
  }
}

class _FixedAuth extends AuthNotifier {
  _FixedAuth(super.api, Map<String, dynamic> user) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: user,
      bootstrapped: true,
    );
  }
}

/// Shows the wallet balance, as the Referral and Profile pages do.
class _Balance extends ConsumerWidget {
  const _Balance();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final points = ref.watch(rewardsWalletPointsProvider).valueOrNull;
    return Text('balance $points');
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  Future<(GoRouter, _FakeApi)> pump(WidgetTester tester, String role) async {
    final api = _FakeApi();
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (_, _) => const Scaffold(body: _Balance()),
        ),
        for (final p in [
          '/notifications',
          '/investor/notifications',
          '/cp/notifications',
          '/profile/referral/points',
          '/investor/referral/points',
        ])
          GoRoute(
            path: p,
            builder: (_, s) => Scaffold(body: Text('page ${s.uri.path}')),
          ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith(
            (ref) => _FixedAuth(api, {'_id': 'u1', 'role': role}),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => PushNotificationsScope(
            router: router,
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (router, api);
  }

  const awarded = {
    'type': 'POINTS_AWARDED',
    'points': '500',
    'referralId': 'ref1',
  };
  const approved = {
    'type': 'REDEMPTION_APPROVED',
    'redemptionId': 'rd1',
    'rewardTitle': 'Gift Voucher',
    'points': '500',
  };
  const rejected = {
    'type': 'REDEMPTION_REJECTED',
    'redemptionId': 'rd1',
    'rewardTitle': 'Gift Voucher',
    'points': '500',
    'pointsReturned': '500',
  };

  for (final data in [awarded, approved, rejected]) {
    final type = data['type'];
    testWidgets('customer: a $type tap opens POINT HISTORY', (tester) async {
      await pump(tester, 'user');
      PushNotifications.debugTap(Map<String, dynamic>.from(data));
      await tester.pumpAndSettle();
      expect(find.text('page /profile/referral/points'), findsOneWidget);
    });

    testWidgets('investor: a $type tap opens POINT HISTORY', (tester) async {
      await pump(tester, 'investor');
      PushNotifications.debugTap(Map<String, dynamic>.from(data));
      await tester.pumpAndSettle();
      expect(find.text('page /investor/referral/points'), findsOneWidget);
    });
  }

  testWidgets('partner: no reward wallet, so Notifications', (tester) async {
    await pump(tester, 'cp');
    PushNotifications.debugTap(Map<String, dynamic>.from(awarded));
    await tester.pumpAndSettle();
    expect(find.text('page /cp/notifications'), findsOneWidget);
  });

  testWidgets('arriving while open, it refreshes the balance', (tester) async {
    final (_, api) = await pump(tester, 'user');
    expect(find.text('balance 1001'), findsOneWidget);
    for (final (data, shown) in [
      (awarded, 'balance 1002'),
      (approved, 'balance 1003'),
      (rejected, 'balance 1004'),
    ]) {
      PushNotifications.debugForeground(Map<String, dynamic>.from(data));
      await tester.pumpAndSettle();
      expect(find.text(shown), findsOneWidget, reason: data['type']);
    }
    // Anything else leaves it.
    PushNotifications.debugForeground({
      'type': 'TICKET_REPLY',
      'ticketId': 't',
    });
    await tester.pumpAndSettle();
    expect(api.walletReads, 4);
  });
}
