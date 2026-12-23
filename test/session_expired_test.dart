import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/widgets/session_expired_scope.dart';

/// Expired sign-in (backend audit point 8): when the server answers 401 while
/// the app is open, the user goes to the login page. A 503 or a network
/// error must never sign them out, and neither may a wrong password.

/// Answers every request with [status].
class _Adapter implements HttpClientAdapter {
  _Adapter(this.status);
  int status;
  final List<RequestOptions> seen = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    seen.add(options);
    if (status == 0) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
      );
    }
    return ResponseBody.fromString(
      jsonEncode({'status': false, 'message': 'Invalid or expired token'}),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// An AuthNotifier already signed in as [role], without network.
class _SignedIn extends AuthNotifier {
  _SignedIn(super.api, String role) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: {'_id': 'u1', 'role': role},
      bootstrapped: true,
    );
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Map<String, String> store;

  setUp(() {
    store = {};
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async {
        final args = (call.arguments as Map?) ?? const {};
        final key = args['key']?.toString() ?? '';
        switch (call.method) {
          case 'write':
            store[key] = args['value'].toString();
          case 'read':
            return store[key];
          case 'delete':
            store.remove(key);
        }
        return null;
      },
    );
  });

  group('which 401s end the session', () {
    test('a signed request to an ordinary page does', () {
      for (final p in [
        '/api/auth/me',
        '/api/tickets',
        '/api/cp/visits',
        '/api/customization/my-units',
      ]) {
        expect(ApiClient.isExpiredSession(p), isTrue, reason: p);
      }
    });

    test('a wrong password, code or sign-in does not', () {
      for (final p in [
        '/api/auth/login',
        '/api/investor/login',
        '/api/auth/verify-otp',
        '/api/auth/send-otp',
        '/api/auth/change-password',
        '/api/investor/change-password',
        '/api/auth/reset-password',
        '/api/auth/register',
        '/api/devices',
      ]) {
        expect(ApiClient.isExpiredSession(p), isFalse, reason: p);
      }
    });
  });

  group('the server call reports it', () {
    late ApiClient api;
    late _Adapter adapter;
    late List<String> told;

    setUp(() {
      api = ApiClient(baseUrl: 'http://api.example.com');
      adapter = _Adapter(401);
      api.dio.httpClientAdapter = adapter;
      told = [];
      api.onSessionExpired = told.add;
      store['jwt_token'] = 'tok-1';
    });

    Future<void> call(String path) async {
      try {
        await api.dio.get(path);
      } on DioException catch (_) {}
    }

    test('401 on a signed request: told, with the token sent', () async {
      await call('/api/tickets');
      expect(told, ['tok-1']);
    });

    test('503 and no connection: never told', () async {
      adapter.status = 503;
      await call('/api/tickets');
      adapter.status = 0;
      await call('/api/tickets');
      expect(told, isEmpty);
    });

    test('401 without a token (not signed in): not told', () async {
      store.remove('jwt_token');
      await call('/api/tickets');
      expect(told, isEmpty);
    });

    test('401 on a wrong password: not told', () async {
      await call('/api/auth/change-password');
      expect(told, isEmpty);
    });
  });

  group('the sign-in state', () {
    test('a dead saved token signs out and names the portal', () async {
      store['jwt_token'] = 'tok-1';
      store['cached_user'] = '{"_id":"u1","role":"cp"}';
      final api = ApiClient(baseUrl: 'http://api.example.com')
        ..dio.httpClientAdapter = _Adapter(401);
      final auth = _SignedIn(api, 'cp');
      final roles = <String>[];
      final sub = auth.sessionExpired.listen(roles.add);

      api.onSessionExpired!('tok-1');
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(auth.state.status, AuthStatus.initial);
      expect(auth.state.user, isNull);
      expect(auth.state.bootstrapped, isTrue);
      expect(roles, ['cp']);
      expect(store.containsKey('jwt_token'), isFalse);
      expect(store.containsKey('cached_user'), isFalse);
      await sub.cancel();
    });

    test('a late 401 for an older token changes nothing', () async {
      store['jwt_token'] = 'tok-new';
      final api = ApiClient(baseUrl: 'http://api.example.com');
      final auth = _SignedIn(api, 'investor');
      final roles = <String>[];
      final sub = auth.sessionExpired.listen(roles.add);

      api.onSessionExpired!('tok-old');
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(auth.state.status, AuthStatus.authenticated);
      expect(roles, isEmpty);
      expect(store['jwt_token'], 'tok-new');
      await sub.cancel();
    });

    test('many 401s at once sign out once', () async {
      store['jwt_token'] = 'tok-1';
      final api = ApiClient(baseUrl: 'http://api.example.com')
        ..dio.httpClientAdapter = _Adapter(401);
      final auth = _SignedIn(api, 'customer');
      final roles = <String>[];
      final sub = auth.sessionExpired.listen(roles.add);

      for (var i = 0; i < 5; i++) {
        api.onSessionExpired!('tok-1');
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(roles, ['customer']);
      await sub.cancel();
    });
  });

  group('login page per portal', () {
    test('paths', () {
      expect(loginPathForRole('cp'), '/auth/cp/login');
      expect(loginPathForRole('investor'), '/investor/login');
      expect(loginPathForRole('customer'), '/login');
      expect(loginPathForRole(''), '/login');
    });

    for (final c in const [
      ('cp', '/auth/cp/login'),
      ('investor', '/investor/login'),
      ('customer', '/login'),
    ]) {
      testWidgets('${c.$1}: opens ${c.$2} and says why', (tester) async {
        store['jwt_token'] = 'tok-1';
        final api = ApiClient(baseUrl: 'http://api.example.com')
          ..dio.httpClientAdapter = _Adapter(401);
        final router = GoRouter(
          initialLocation: '/home',
          routes: [
            for (final p in const [
              '/home',
              '/login',
              '/auth/cp/login',
              '/investor/login',
            ])
              GoRoute(
                path: p,
                builder: (_, _) => Scaffold(body: Text('page $p')),
              ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              apiClientProvider.overrideWithValue(api),
              authProvider.overrideWith((ref) => _SignedIn(api, c.$1)),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              builder: (context, child) =>
                  SessionExpiredScope(router: router, child: child!),
            ),
          ),
        );
        expect(find.text('page /home'), findsOneWidget);

        await tester.runAsync(() async {
          api.onSessionExpired!('tok-1');
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pumpAndSettle();

        expect(find.text('page ${c.$2}'), findsOneWidget);
        expect(
          find.text('Your session has expired. Please sign in again.'),
          findsOneWidget,
        );
      });
    }
  });
}
