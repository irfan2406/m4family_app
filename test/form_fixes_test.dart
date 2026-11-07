import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';
import 'package:m4_mobile/presentation/screens/auth/cp_signup_screen.dart';
import 'package:m4_mobile/presentation/screens/support/schedule_visit_screen.dart';

/// Form fixes that can't be exercised on a signed-in phone:
/// - Schedule Visit asks for a phone when the account has none.
/// - CP sign-up requires an e-mail (Forgot Password is e-mail only).
/// - A login that fails after the token was saved removes it again.
class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://localhost');

  int registerCalls = 0;
  int leadCalls = 0;

  @override
  Future<Response> register(Map<String, dynamic> body) async {
    registerCalls++;
    return Response(
      requestOptions: RequestOptions(path: '/api/auth/register'),
      statusCode: 201,
      data: {'status': true},
    );
  }

  @override
  Future<Response> submitLead(Map<String, dynamic> data) async {
    leadCalls++;
    return Response(
      requestOptions: RequestOptions(path: '/api/leads'),
      statusCode: 201,
      data: {'status': true},
    );
  }

  // Logins succeed, then reading the profile fails.
  @override
  Future<Response> loginWithPassword(String identifier, String password) async =>
      Response(
        requestOptions: RequestOptions(path: '/api/auth/login'),
        statusCode: 200,
        data: {
          'status': true,
          'data': {
            'accessToken': 'cp-token',
            'user': {'role': 'cp'},
          },
        },
      );

  @override
  Future<Response> investorLogin(String identifier, String password) async =>
      Response(
        requestOptions: RequestOptions(path: '/api/investor/login'),
        statusCode: 200,
        data: {
          'status': true,
          'data': {
            'token': 'inv-token',
            'user': {'role': 'investor'},
          },
        },
      );

  @override
  Future<Response> getCurrentUser() async => throw DioException(
    requestOptions: RequestOptions(path: '/api/auth/me'),
    type: DioExceptionType.connectionError,
  );
}

class _FixedAuth extends AuthNotifier {
  _FixedAuth(ApiClient api, Map<String, dynamic> user) : super(api) {
    state = AuthState(user: user, bootstrapped: true);
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  // In-memory stand-in for the phone's secure storage.
  final store = <String, String>{};

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async {
        final args = (call.arguments as Map?) ?? const {};
        final key = args['key']?.toString();
        switch (call.method) {
          case 'write':
            store[key!] = args['value'].toString();
            return null;
          case 'read':
            return store[key];
          case 'delete':
            store.remove(key);
            return null;
          case 'deleteAll':
            store.clear();
            return null;
          case 'readAll':
            return Map<String, String>.from(store);
          case 'containsKey':
            return store.containsKey(key);
        }
        return null;
      },
    );
  });
  setUp(store.clear);

  Future<_FakeApi> pumpScheduleVisit(
    WidgetTester tester,
    Map<String, dynamic> user,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 1400);
    addTearDown(tester.view.reset);
    final api = _FakeApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => _FixedAuth(api, user)),
          projectsProvider.overrideWith((ref) async => const <dynamic>[]),
        ],
        child: const MaterialApp(home: ScheduleVisitScreen()),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    return api;
  }

  group('Schedule Visit phone', () {
    testWidgets('an investor with no phone saved is asked for one', (t) async {
      await pumpScheduleVisit(t, {'role': 'investor', 'fullName': 'Irfan'});
      expect(t.takeException(), isNull);
      expect(find.text('PHONE NUMBER'), findsOneWidget);
    });

    testWidgets('an empty phone stops the request with a clear reason', (
      t,
    ) async {
      final api = await pumpScheduleVisit(t, {'role': 'investor'});
      await t.ensureVisible(find.text('SECURE BOOKING'));
      await t.tap(find.text('SECURE BOOKING'));
      await t.pump();
      expect(find.text('Please enter your phone number'), findsOneWidget);
      expect(api.leadCalls, 0);
      await t.pump(const Duration(seconds: 5)); // let animations finish
    });

    for (final role in ['user', 'investor']) {
      testWidgets('$role with a phone on the account: no extra field', (
        t,
      ) async {
        await pumpScheduleVisit(t, {'role': role, 'phone': '9721591880'});
        expect(find.text('PHONE NUMBER'), findsNothing);
      });
    }
  });

  group('CP sign-up e-mail', () {
    Future<_FakeApi> pumpSignup(WidgetTester t) async {
      t.view.devicePixelRatio = 1.0;
      // Wide: the test font draws every letter as a full square, so the
      // button label would overflow a phone-width test screen.
      t.view.physicalSize = const Size(800, 2600);
      addTearDown(t.view.reset);
      final api = _FakeApi();
      await t.pumpWidget(
        ProviderScope(
          overrides: [apiClientProvider.overrideWithValue(api)],
          // The page reads GoRouterState, so it needs the router around it.
          child: MaterialApp.router(
            routerConfig: GoRouter(
              routes: [
                GoRoute(path: '/', builder: (_, _) => const CpSignupScreen()),
              ],
            ),
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 500));
      return api;
    }

    testWidgets('the e-mail field is marked required', (t) async {
      await pumpSignup(t);
      expect(find.text('EMAIL *'), findsOneWidget);
    });

    testWidgets('no e-mail: blocked before anything is sent', (t) async {
      final api = await pumpSignup(t);
      final fields = find.byType(TextField);
      await t.enterText(fields.at(0), 'Shiva Test'); // full name
      await t.enterText(fields.at(3), '9721588890'); // phone
      await t.enterText(fields.at(7), 'Secret123'); // password
      await t.ensureVisible(find.text('COMPLETE REGISTRATION'));
      await t.tap(find.text('COMPLETE REGISTRATION'));
      await t.pump();
      expect(find.text('Please enter your email address'), findsOneWidget);
      expect(api.registerCalls, 0);
      await t.pump(const Duration(seconds: 5)); // let the snackbar finish
    });
  });

  group('failed login leaves no saved session', () {
    test('CP: profile fails after login -> token removed, plain message', () async {
      final auth = AuthNotifier(_FakeApi());
      await Future<void>.delayed(Duration.zero);
      final msg = await auth.loginCpWithPassword('9721588890', 'pw');
      expect(msg, isNotNull);
      expect(msg, isNot(contains('DioException')));
      expect(store.containsKey('jwt_token'), isFalse);
      expect(auth.state.status, isNot(AuthStatus.authenticated));
    });

    test('Investor: profile fails after login -> token removed', () async {
      final auth = AuthNotifier(_FakeApi());
      await Future<void>.delayed(Duration.zero);
      final msg = await auth.loginInvestorWithPassword('a@b.com', 'pw');
      expect(msg, isNotNull);
      expect(msg, isNot(contains('DioException')));
      expect(store.containsKey('jwt_token'), isFalse);
    });
  });
}
