import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Investor settings (the gear on My Profile) open Change Password and
/// Deactivate Account, as the website's investor settings do. Both pages were
/// in the app, but nothing opened them (found Dec 16 and Dec 24, 2026).
class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://localhost');

  Response _ok(dynamic data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getCurrentUser() async => _ok(const {
    'fullName': 'Asha Rao',
    'email': 'asha@example.com',
    'phone': '9876543210',
  });

  @override
  Future<Response> getMyPreferences() async => _ok(const {});
}

class _FixedAuth extends AuthNotifier {
  _FixedAuth(super.api) {
    state = AuthState(
      status: AuthStatus.authenticated,
      role: 'investor',
      user: const {'fullName': 'Asha Rao', 'role': 'investor'},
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

  Future<void> open(WidgetTester tester, {double width = 411}) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = Size(width, 1400);
    addTearDown(tester.view.reset);
    final api = _FakeApi();
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const InvestorSettingsScreen()),
        GoRoute(
          path: '/investor/profile/change-password',
          builder: (_, _) => const Scaffold(body: Text('CHANGE PAGE')),
        ),
        GoRoute(
          path: '/investor/profile/delete-account',
          builder: (_, _) => const Scaffold(body: Text('DEACTIVATE PAGE')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => _FixedAuth(api)),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> tapRow(WidgetTester tester, String title) async {
    await tester.ensureVisible(find.text(title));
    await tester.pump();
    await tester.tap(find.text(title));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('CHANGE PASSWORD opens the change-password page', (tester) async {
    await open(tester);
    expect(find.text('UPDATE YOUR SIGN-IN PASSWORD'), findsOneWidget);
    await tapRow(tester, 'CHANGE PASSWORD');
    expect(find.text('CHANGE PAGE'), findsOneWidget);
  });

  testWidgets('DEACTIVATE ACCOUNT opens the deactivate page', (tester) async {
    await open(tester);
    await tapRow(tester, 'DEACTIVATE ACCOUNT');
    expect(find.text('DEACTIVATE PAGE'), findsOneWidget);
  });

  testWidgets('the rest of the page is unchanged', (tester) async {
    await open(tester);
    for (final t in [
      'PERSONAL DETAIL',
      'SECURITY & ACCESS',
      'NOTIFICATIONS',
      'PRIVACY MODE',
      'SIGN OUT ON ALL DEVICES',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
  });

  for (final width in <double>[320, 360]) {
    testWidgets('${width.toInt()}dp: no overflow', (tester) async {
      await open(tester, width: width);
      expect(tester.takeException(), isNull);
    });
  }
}
