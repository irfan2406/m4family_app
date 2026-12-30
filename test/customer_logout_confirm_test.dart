import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/profile/profile_screen.dart';

/// Customer portal > Profile > LOG OUT.
///
/// Dec 29: one tap on LOG OUT signed the customer out at once. It now asks
/// first in a popup (YES, LOG OUT / BACK); only YES logs out.
class _FixedAuth extends AuthNotifier {
  _FixedAuth(super.api, Map<String, dynamic> user) {
    state = AuthState(user: user, bootstrapped: true);
  }

  int logouts = 0;

  @override
  Future<void> logout() async {
    logouts++;
    state = AuthState(bootstrapped: true);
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

  final popup = find.byType(Dialog);
  Finder inPopup(String text) =>
      find.descendant(of: popup, matching: find.text(text));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<_FixedAuth> pump(
    WidgetTester tester, {
    Size size = const Size(411, 1600),
    bool dark = false,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);

    final api = ApiClient(baseUrl: 'http://localhost');
    final auth = _FixedAuth(api, {
      '_id': 'u1',
      'role': 'user',
      'fullName': 'Test Customer',
    });
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const ProfileScreen()),
        GoRoute(
          path: '/home',
          builder: (_, _) => const Scaffold(body: Text('GUEST HOME')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => auth),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          theme: ThemeData(
            brightness: dark ? Brightness.dark : Brightness.light,
          ),
        ),
      ),
    );
    await settle(tester);
    return auth;
  }

  Future<void> tapLogOut(WidgetTester tester) async {
    await tester.ensureVisible(find.text('LOG OUT'));
    await tester.pump();
    await tester.tap(find.text('LOG OUT'));
    await settle(tester);
  }

  testWidgets('one tap on LOG OUT asks first and does not log out', (
    tester,
  ) async {
    final auth = await pump(tester);
    await tapLogOut(tester);

    expect(popup, findsOneWidget);
    expect(inPopup('Log Out?'), findsOneWidget);
    expect(
      inPopup(
        'Are you sure you want to log out? You can sign in again at any time.',
      ),
      findsOneWidget,
    );
    expect(inPopup('YES, LOG OUT'), findsOneWidget);
    expect(inPopup('BACK'), findsOneWidget);
    expect(auth.logouts, 0);
    expect(find.text('GUEST HOME'), findsNothing);
  });

  testWidgets('BACK closes the popup and keeps the user signed in', (
    tester,
  ) async {
    final auth = await pump(tester);
    await tapLogOut(tester);
    await tester.tap(inPopup('BACK'));
    await settle(tester);

    expect(popup, findsNothing);
    expect(auth.logouts, 0);
    expect(find.text('MY PROFILE'), findsOneWidget);
  });

  testWidgets('a tap outside or the phone Back button also keeps them in', (
    tester,
  ) async {
    final auth = await pump(tester);
    await tapLogOut(tester);
    await tester.tapAt(const Offset(8, 8));
    await settle(tester);
    expect(popup, findsNothing);

    await tapLogOut(tester);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(popup, findsNothing);
    expect(auth.logouts, 0);
  });

  testWidgets('YES, LOG OUT logs out once and opens the guest home', (
    tester,
  ) async {
    final auth = await pump(tester);
    await tapLogOut(tester);
    await tester.tap(inPopup('YES, LOG OUT'));
    await settle(tester);

    expect(auth.logouts, 1);
    expect(popup, findsNothing);
    expect(find.text('GUEST HOME'), findsOneWidget);
  });

  testWidgets('quick repeat taps open one popup only', (tester) async {
    final auth = await pump(tester);
    await tester.ensureVisible(find.text('LOG OUT'));
    await tester.pump();
    await tester.tap(find.text('LOG OUT'));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(find.text('LOG OUT'), warnIfMissed: false);
    await settle(tester);

    expect(popup, findsOneWidget);
    expect(auth.logouts, 0);
  });

  testWidgets('popup is cream in light mode and navy in dark mode', (
    tester,
  ) async {
    await pump(tester);
    await tapLogOut(tester);
    expect(
      tester.widget<Dialog>(popup).backgroundColor,
      const Color(0xFFF4EFE3),
    );
    await tester.tap(inPopup('BACK'));
    await settle(tester);

    await pump(tester, dark: true);
    await tapLogOut(tester);
    expect(
      tester.widget<Dialog>(popup).backgroundColor,
      const Color(0xFF141B3A),
    );
  });

  testWidgets('fits a small 320dp phone without overflow', (tester) async {
    await pump(tester, size: const Size(320, 568));
    await tapLogOut(tester);
    expect(tester.takeException(), isNull);
    expect(inPopup('YES, LOG OUT'), findsOneWidget);
  });

  testWidgets('iOS uses the native alert: Cancel keeps, Log Out leaves', (
    tester,
  ) async {
    final auth = await pump(tester);
    await tapLogOut(tester);
    expect(find.text('Log Out'), findsWidgets);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(auth.logouts, 0);

    await tapLogOut(tester);
    await tester.tap(find.text('Log Out').last);
    await settle(tester);
    expect(auth.logouts, 1);
    expect(find.text('GUEST HOME'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
