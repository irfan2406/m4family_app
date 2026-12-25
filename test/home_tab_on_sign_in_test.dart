import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/cp_shell_provider.dart';
import 'package:m4_mobile/presentation/providers/investor_shell_provider.dart';
import 'package:m4_mobile/presentation/widgets/guest_main_shell.dart';
import 'package:m4_mobile/presentation/widgets/home_tab_on_sign_in_scope.dart';
import 'package:m4_mobile/presentation/widgets/main_shell.dart';

/// Logging out from any page and signing in again opened the portal on the
/// tab it was on at logout (Profile, Support…), because each portal's open
/// tab is an app-wide value that nothing reset. Every portal now opens on
/// Home after signing out and in again.
class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://localhost');

  @override
  Future<Response> loginWithPassword(
    String identifier,
    String password,
  ) async => Response(
    requestOptions: RequestOptions(path: '/api/auth/login'),
    statusCode: 200,
    data: {
      'status': true,
      'data': {
        'accessToken': 'token',
        'user': {'_id': 'u1', 'role': 'cp'},
      },
    },
  );

  @override
  Future<Response> getCurrentUser() async => Response(
    requestOptions: RequestOptions(path: '/api/auth/me'),
    statusCode: 200,
    data: {
      'status': true,
      'data': {'_id': 'u1', 'role': 'cp', 'firstName': 'Ravi'},
    },
  );
}

/// The real AuthNotifier, starting from a chosen state.
class _Auth extends AuthNotifier {
  _Auth(super.api, AuthState start) {
    state = start;
  }

  void set(AuthState next) => state = next;
}

AuthState _signedIn(String role) => AuthState(
  status: AuthStatus.authenticated,
  user: {'_id': 'u1', 'role': role},
  bootstrapped: true,
);

AuthState get _signedOut =>
    AuthState(status: AuthStatus.initial, bootstrapped: true);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  Future<(ProviderContainer, _Auth)> pump(
    WidgetTester tester,
    AuthState start,
  ) async {
    final api = _FakeApi();
    late _Auth auth;
    final c = ProviderContainer(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        authProvider.overrideWith((ref) => auth = _Auth(api, start)),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const HomeTabOnSignInScope(child: SizedBox()),
      ),
    );
    c.read(authProvider);
    await tester.pump();
    return (c, auth);
  }

  /// Every portal left on a tab other than Home.
  void leaveOnOtherTabs(ProviderContainer c) {
    c.read(navigationProvider.notifier).state = 9; // customer Profile
    c.read(previousNavigationProvider.notifier).state = 3;
    c.read(cpNavigationIndexProvider.notifier).state = 4; // partner Profile
    c.read(investorNavigationIndexProvider.notifier).state = 3; // Profile
    c.read(guestNavigationProvider.notifier).state = 2;
  }

  void expectTabs(ProviderContainer c, List<int> tabs) {
    expect([
      c.read(navigationProvider),
      c.read(previousNavigationProvider),
      c.read(cpNavigationIndexProvider),
      c.read(investorNavigationIndexProvider),
      c.read(guestNavigationProvider),
    ], tabs);
  }

  const home = [0, 0, 0, 0, 0];
  const other = [9, 3, 4, 3, 2];

  for (final role in ['customer', 'cp', 'investor']) {
    testWidgets('$role: LOGOUT from any tab puts every portal on Home', (
      tester,
    ) async {
      final (c, auth) = await pump(tester, _signedIn(role));
      leaveOnOtherTabs(c);
      await auth.logout(); // the real LOGOUT
      expectTabs(c, home);
      expect(c.read(authProvider).status, AuthStatus.initial);
    });
  }

  testWidgets('the server ending the session also goes back to Home', (
    tester,
  ) async {
    final (c, auth) = await pump(tester, _signedIn('investor'));
    leaveOnOtherTabs(c);
    auth.set(_signedOut);
    expectTabs(c, home);
  });

  testWidgets('signing in from a login page opens Home', (tester) async {
    final (c, auth) = await pump(tester, _signedOut);
    leaveOnOtherTabs(c);
    // The real partner login (the customer OTP and investor logins end the
    // same way: signed out → signed in).
    final error = await auth.loginCpWithPassword('CP001', 'secret');
    expect(error, isNull);
    expect(c.read(authProvider).status, AuthStatus.authenticated);
    expectTabs(c, home);
  });

  testWidgets('log out on Profile, sign in again: Home, not Profile', (
    tester,
  ) async {
    final (c, auth) = await pump(tester, _signedIn('cp'));
    c.read(cpNavigationIndexProvider.notifier).state = 4;
    await auth.logout();
    // Browsing as a guest in between.
    c.read(guestNavigationProvider.notifier).state = 1;
    await auth.loginCpWithPassword('CP001', 'secret');
    expect(c.read(cpNavigationIndexProvider), 0);
    expect(c.read(guestNavigationProvider), 0);
  });

  testWidgets('the start-up session check does not move any tab', (
    tester,
  ) async {
    // App start with a saved session: the real start-up check reads the
    // saved token, restores the account, and only then finishes starting.
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async =>
          call.method == 'read' && (call.arguments as Map)['key'] == 'jwt_token'
          ? 'saved-token'
          : null,
    );
    addTearDown(
      () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (call) async => null,
      ),
    );
    final api = _FakeApi();
    final c = ProviderContainer(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        authProvider.overrideWith((ref) => AuthNotifier(api)),
      ],
    );
    addTearDown(c.dispose);
    // Tabs already set before the session check finishes (e.g. by a page
    // opened from a tapped phone notification).
    leaveOnOtherTabs(c);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const HomeTabOnSignInScope(child: SizedBox()),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(c.read(authProvider).status, AuthStatus.authenticated);
    expect(c.read(authProvider).bootstrapped, isTrue);
    expectTabs(c, other);
  });

  testWidgets('refreshing the signed-in account does not move any tab', (
    tester,
  ) async {
    final (c, auth) = await pump(tester, _signedIn('customer'));
    leaveOnOtherTabs(c);
    auth.setUser({'_id': 'u1', 'role': 'customer', 'firstName': 'New'});
    auth.set(_signedIn('customer'));
    expectTabs(c, other);
  });

  testWidgets('a failed or unfinished login does not move any tab', (
    tester,
  ) async {
    final (c, auth) = await pump(tester, _signedOut);
    leaveOnOtherTabs(c);
    for (final status in [
      AuthStatus.loading,
      AuthStatus.otpSent,
      AuthStatus.error,
      AuthStatus.initial,
    ]) {
      auth.set(AuthState(status: status, bootstrapped: true));
    }
    // Investor temporary key: must set a new password, not signed in yet.
    auth.set(
      AuthState(
        status: AuthStatus.initial,
        bootstrapped: true,
        mustChangePassword: true,
      ),
    );
    expectTabs(c, other);
  });

  test('resetPortalTabs is used for all four portals', () {
    final src = File(
      'lib/presentation/widgets/home_tab_on_sign_in_scope.dart',
    ).readAsStringSync();
    for (final p in [
      'navigationProvider',
      'previousNavigationProvider',
      'cpNavigationIndexProvider',
      'investorNavigationIndexProvider',
      'guestNavigationProvider',
    ]) {
      expect(src, contains('ref.read($p.notifier).state = 0;'), reason: p);
    }
  });

  test('the app root has it, around every page', () {
    final main = File('lib/main.dart').readAsStringSync();
    final builder = main.indexOf('builder: (context, child) {');
    final scope = main.indexOf('child: HomeTabOnSignInScope(', builder);
    final frame = main.indexOf('child: TabletFrame(', builder);
    expect(builder, greaterThan(0));
    expect(scope, greaterThan(builder));
    expect(frame, greaterThan(scope));
  });
}
