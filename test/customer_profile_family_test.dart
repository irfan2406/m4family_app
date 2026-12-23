import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/profile/profile_screen.dart';

/// Customer portal > Profile.
///
/// MY FAMILY was taken off this screen in September, then put back on
/// purpose on Oct 22 (commit e0d0553), as one card above PROPERTY SERVICES,
/// the same as the investor profile's FAMILY section. This pins the card,
/// where it leads, and that nothing around it changed.
class _FixedAuth extends AuthNotifier {
  _FixedAuth(super.api, Map<String, dynamic> user) {
    state = AuthState(user: user, bootstrapped: true);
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

  Future<void> pump(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 1600);
    addTearDown(tester.view.reset);

    final api = ApiClient(baseUrl: 'http://localhost');
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const ProfileScreen()),
        GoRoute(
          path: '/profile/family',
          builder: (_, _) => const Scaffold(body: Text('FAMILY MEMBERS PAGE')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith(
            (ref) => _FixedAuth(api, {
              '_id': 'u1',
              'role': 'user',
              'fullName': 'Test Customer',
            }),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  testWidgets('MY FAMILY is on the customer profile, above PROPERTY SERVICES', (
    tester,
  ) async {
    await pump(tester);
    expect(tester.takeException(), isNull);

    expect(find.text('FAMILY'), findsOneWidget);
    expect(find.text('MY FAMILY'), findsOneWidget);
    expect(find.text('MANAGE YOUR FAMILY DETAILS'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('MY FAMILY')).dy,
      lessThan(tester.getTopLeft(find.text('PROPERTY SERVICES')).dy),
    );
  });

  testWidgets('MY FAMILY opens the family members page', (tester) async {
    await pump(tester);
    await tester.tap(find.text('MY FAMILY'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('FAMILY MEMBERS PAGE'), findsOneWidget);
  });

  testWidgets('everything around it is untouched', (tester) async {
    await pump(tester);

    expect(find.text('PROPERTY SERVICES'), findsOneWidget);
    expect(find.text('MY PROPERTIES'), findsOneWidget);
    expect(find.text('MANAGEMENT & SUPPORT'), findsOneWidget);
    expect(find.text('MY CUSTOM VIEWS'), findsOneWidget);
    expect(find.text('M4 REFERRAL PROGRAM'), findsOneWidget);
  });
}
