import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';

/// The profile kept on the phone, for opening the app without internet, must
/// be the signed-in account's. It outlived a logout and a sign-in did not
/// replace it, so the next person could open the app as the previous one.
class _FakeApi extends ApiClient {
  _FakeApi(this.me) : super(baseUrl: 'http://localhost');

  /// What /me answers; null = no internet.
  Map<String, dynamic>? me;

  Response _ok(dynamic data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  Response _session() => _ok({
    'accessToken': 'token-${me!['_id']}',
    'user': {'role': me!['role']},
  });

  @override
  Future<Response> sendOtp(String identifier, String role) async =>
      _ok(const {});

  @override
  Future<Response> verifyOtp(String id, String code, String role) async =>
      _session();

  @override
  Future<Response> loginWithPassword(String id, String password) async =>
      _session();

  @override
  Future<Response> investorLogin(String id, String password) async =>
      _session();

  @override
  Future<Response> getCurrentUser() async {
    if (me == null) {
      throw DioException(
        requestOptions: RequestOptions(path: '/api/auth/me'),
        type: DioExceptionType.connectionError,
      );
    }
    return _ok(me);
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Map<String, String> store;
  late bool profileWriteFails;

  setUp(() {
    store = {};
    profileWriteFails = false;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async {
        final args = (call.arguments as Map?) ?? const {};
        final key = args['key']?.toString() ?? '';
        switch (call.method) {
          case 'write':
            if (profileWriteFails && key == 'cached_user') {
              throw PlatformException(code: 'keystore');
            }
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

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 50));

  Future<AuthNotifier> signIn(Map<String, dynamic> me) async {
    final auth = AuthNotifier(_FakeApi(me));
    await settle();
    switch (me['role']) {
      case 'cp':
        expect(await auth.loginCpWithPassword('id', 'pw'), isNull);
      case 'investor':
        expect(await auth.loginInvestorWithPassword('id', 'pw'), isNull);
      default:
        await auth.sendOtp('+919999999999', 'CUSTOMER');
        await auth.verifyOtp('123456');
    }
    expect(auth.state.status, AuthStatus.authenticated);
    return auth;
  }

  /// Closes the app and opens it again without internet.
  Future<AuthState> reopenOffline() async {
    final auth = AuthNotifier(_FakeApi(null));
    await settle();
    expect(auth.state.bootstrapped, isTrue);
    return auth.state;
  }

  Map<String, dynamic> account(String id, String role) => {
    '_id': id,
    'role': role,
    'fullName': 'Name $id',
  };

  for (final role in ['cp', 'investor', 'user']) {
    test('$role: after a new sign-in, offline opens as that account', () async {
      // Left behind by the previous person (older versions kept it).
      store['cached_user'] = jsonEncode(account('a', 'cp'));
      await signIn(account('b', role));
      final state = await reopenOffline();
      expect(state.status, AuthStatus.authenticated);
      expect(state.user, account('b', role));
    });

    test('$role: logging out leaves nothing of the account behind', () async {
      final auth = await signIn(account('a', role));
      expect(store.keys, containsAll(['jwt_token', 'cached_user']));
      await auth.logout();
      await settle();
      expect(auth.state.user, isNull);
      expect(store, isEmpty);
      expect((await reopenOffline()).status, AuthStatus.initial);
    });
  }

  test(
    'profile cannot be saved: signed in, but never as the last one',
    () async {
      store['cached_user'] = jsonEncode(account('a', 'cp'));
      profileWriteFails = true;
      final auth = await signIn(account('b', 'cp'));
      expect(auth.state.user?['_id'], 'b');
      expect(store.containsKey('cached_user'), isFalse);
    },
  );

  test('an online start still refreshes the saved profile', () async {
    await signIn(account('a', 'user'));
    AuthNotifier(_FakeApi({...account('a', 'user'), 'fullName': 'New name'}));
    await settle();
    expect((await reopenOffline()).user?['fullName'], 'New name');
  });
}
