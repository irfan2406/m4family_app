import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_referral_screen.dart';

/// Partner › Refer Friend. The API spec (23 Dec 2026) names the client
/// `clientName` / `clientPhone` for POST /api/cp/referrals; the form sent only
/// `name`/`phone` and `referralName`/`referralPhone`. It now sends the
/// spec's names too, and keeps the old ones.
const _projectId = '64b0c0ffee0000000000abcd';

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://localhost');

  final referrals = <Map<String, dynamic>>[];

  Response _ok(dynamic data, [int code = 200]) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: code,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getCpWallet() async => _ok(const {'cpId': 'CP123456'});
  @override
  Future<Response> getCpReferrals() async => _ok(const []);
  @override
  Future<Response> createCpReferral(Map<String, dynamic> body) async {
    referrals.add(body);
    return _ok(const {}, 201);
  }
}

class _SignedIn extends AuthNotifier {
  _SignedIn(super.api) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: const {'_id': 'u1', 'role': 'cp'},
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

  Future<void> settle(WidgetTester t, [int frames = 4]) async {
    for (var i = 0; i < frames; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
  }

  testWidgets('the referral carries clientName and clientPhone', (t) async {
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = const Size(411, 1400);
    addTearDown(t.view.reset);
    final previous = FlutterError.onError;
    FlutterError.onError = (_) {}; // harness-only font / image errors
    addTearDown(() => FlutterError.onError = previous);
    final api = _FakeApi();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => _SignedIn(api)),
          projectsProvider.overrideWith(
            (ref) async => const [
              {'_id': _projectId, 'title': 'Aura Heights'},
            ],
          ),
        ],
        child: const MaterialApp(home: CpReferralScreen()),
      ),
    );
    await settle(t);

    Future<void> tap(Finder f) async {
      await t.ensureVisible(f.last);
      await t.pump();
      await t.tap(f.last, warnIfMissed: false);
      await settle(t, 3);
    }

    await tap(find.text('REFER FRIEND'));
    final fields = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(TextField),
    );
    await t.enterText(fields.at(0), 'Asha Mehta');
    await t.enterText(fields.at(1), '9876543210');
    await t.pump();
    await tap(find.text('SELECT PROPERTY'));
    await tap(find.text('AURA HEIGHTS'));
    await tap(find.text('SUBMIT REFERRAL'));

    expect(api.referrals, hasLength(1));
    final sent = api.referrals.single;
    expect(sent['clientName'], 'Asha Mehta');
    expect(sent['clientPhone'], '9876543210');
    // The names it sent before stay.
    expect(sent['name'], 'Asha Mehta');
    expect(sent['phone'], '9876543210');
    expect(sent['referralName'], 'Asha Mehta');
    expect(sent['referralPhone'], '9876543210');
    expect(sent['projectId'], _projectId);
    await settle(t, 14);
  });
}
