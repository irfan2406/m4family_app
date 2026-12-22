import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';
import 'package:m4_mobile/presentation/screens/careers/job_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_referral_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_cp_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_referral_screen.dart';
import 'package:m4_mobile/presentation/screens/profile/referral_screen.dart';

/// The pop-up panels (and the Careers APPLY bar) whose last button sat under
/// the phone's own Back / Home / Recent buttons on a 3-button phone, like the
/// CP Site Visit date sheet (date_sheet_nav_buttons_test.dart). Each panel
/// now adds the height of that bar below its last button.
const _navBar = 48.0;

/// A tall phone, so each panel fits without scrolling, with a 48-high
/// 3-button bar.
const _screen = Size(480, 1400);

void _threeButtonPhone(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = _screen;
  tester.view.padding = const FakeViewPadding(bottom: _navBar);
  tester.view.viewPadding = const FakeViewPadding(bottom: _navBar);
  addTearDown(tester.view.reset);
}

/// The tappable box around [label]: the nearest button or tap area.
Finder _buttonOf(String label) => find
    .ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate(
        (w) => w is ButtonStyleButton || w is GestureDetector || w is InkWell,
      ),
    )
    .first;

void _expectAboveNavBar(WidgetTester tester, String label) {
  expect(find.text(label), findsOneWidget, reason: label);
  expect(
    tester.getRect(_buttonOf(label)).bottom,
    lessThanOrEqualTo(_screen.height - _navBar),
    reason: '$label runs under the Back / Home / Recent buttons',
  );
}

Future<void> _frames(WidgetTester tester, [int n = 6]) async {
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://localhost');

  Response _ok(String path, Object? data) => Response(
    requestOptions: RequestOptions(path: path),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getCpWallet() async => _ok('/api/cp/wallet', {'balance': 0});

  @override
  Future<Response> getCpReferrals() async => _ok('/api/cp/referrals', []);

  @override
  Future<Response> getInvestorWallet() async =>
      _ok('/api/investor/wallet', {'balance': 0});

  @override
  Future<Response> getReferralHistory() async =>
      _ok('/api/referrals/history', const []);

  @override
  Future<Response> getReferralDashboard() async => _ok(
    '/api/user/referrals/dashboard',
    {'referrals': const [], 'transactions': const [], 'walletBalance': 0},
  );

  @override
  Future<Response> getPublicConfig() async => _ok('/api/config', const {});

  @override
  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async => _ok(path, const []);
}

class _FixedAuth extends AuthNotifier {
  _FixedAuth(super.api, String role) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: {'_id': 'u1', 'role': role, 'fullName': 'Test Person'},
      bootstrapped: true,
    );
  }
}

Future<void> _pump(WidgetTester tester, Widget home, String role) async {
  _threeButtonPhone(tester);
  final api = _FakeApi();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        authProvider.overrideWith((ref) => _FixedAuth(api, role)),
        projectsProvider.overrideWith(
          (ref) async => const [
            {'_id': 'p1', 'title': 'Skai'},
          ],
        ),
      ],
      child: MaterialApp(home: home),
    ),
  );
  await _frames(tester);
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    // The saved sign-in (flutter_secure_storage): nothing stored.
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  testWidgets('CP Referral form: SUBMIT REFERRAL above the phone buttons', (
    tester,
  ) async {
    await _pump(tester, const CpReferralScreen(), 'cp');
    await tester.tap(find.text('REFER FRIEND').first);
    await _frames(tester);
    _expectAboveNavBar(tester, 'SUBMIT REFERRAL');
  });

  testWidgets(
    'Investor Referral form: SUBMIT REFERRAL above the phone buttons',
    (tester) async {
      await _pump(tester, const InvestorReferralScreen(), 'investor');
      await tester.tap(find.text('REFER FRIEND').first);
      await _frames(tester);
      _expectAboveNavBar(tester, 'SUBMIT REFERRAL');
    },
  );

  testWidgets('Customer Refer a Friend form: submit above the phone buttons', (
    tester,
  ) async {
    await _pump(tester, const ReferralScreen(), 'customer');
    await tester.tap(find.text('REFER FRIEND').first);
    await _frames(tester);
    _expectAboveNavBar(tester, 'SUBMIT LEAD VERIFICATION');
  });

  testWidgets('Investor lead form: SUBMIT LEAD above the phone buttons', (
    tester,
  ) async {
    await _pump(tester, const InvestorCpScreen(), 'investor');
    await tester.tap(find.byIcon(LucideIcons.plus).first);
    await _frames(tester);
    _expectAboveNavBar(tester, 'SUBMIT LEAD');
  });

  testWidgets('Careers job details: APPLY above the phone buttons', (
    tester,
  ) async {
    await _pump(
      tester,
      const JobDetailScreen(
        job: {'_id': 'j1', 'title': 'Site Engineer', 'location': 'Mumbai'},
      ),
      'guest',
    );
    _expectAboveNavBar(tester, 'APPLY FOR THIS POSITION');
  });

  test('every fixed panel keeps room for the phone buttons', () {
    // The panels no on-screen test above opens (they need a whole property
    // or portfolio loaded) are checked in the code instead, with the rest.
    const places = {
      'lib/presentation/screens/investor/investor_cp_screen.dart': 1,
      'lib/presentation/screens/cp/cp_referral_screen.dart': 1,
      'lib/presentation/screens/investor/investor_referral_screen.dart': 1,
      'lib/presentation/screens/profile/referral_screen.dart': 1,
      'lib/presentation/screens/profile/portfolio_screen.dart': 1,
      'lib/presentation/screens/careers/job_detail_screen.dart': 1,
      'lib/presentation/screens/investor/investor_project_detail_screen.dart':
          1,
    };
    places.forEach((path, count) {
      final src = File(path).readAsStringSync();
      expect(
        RegExp(r'MediaQuery\.paddingOf\(\w+\)\.bottom').allMatches(src).length,
        greaterThanOrEqualTo(count),
        reason: '$path lost the room for the phone buttons',
      );
    });
  });
}
