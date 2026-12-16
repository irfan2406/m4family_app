import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_visits_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Visit Tracking opens with the visits saved last time. They were saved for
/// whoever signed in next, so one partner could see another's clients.
class _FakeApi extends ApiClient {
  _FakeApi(this.client, {this.hold}) : super(baseUrl: 'http://localhost');

  final String client;

  /// While set, the server has not answered yet: only saved visits can show.
  final Completer<void>? hold;

  Response _ok(dynamic data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getCpVisits({int page = 1, int limit = 10}) async {
    await hold?.future;
    return _ok({
      'visits': [_visit(client)],
      'page': 1,
      'totalPages': 1,
    });
  }

  @override
  Future<Response> getCpBookings() async => _ok({'bookings': const []});
}

Map<String, dynamic> _visit(String client) => {
  '_id': '6b0000000000000000000001',
  'clientName': client,
  'clientPhone': '9000000000',
  'visitDate': '2026-12-16T00:00:00.000Z',
  'status': 'NEW',
  'project': {'title': 'Ocean View'},
};

class _FixedAuth extends AuthNotifier {
  _FixedAuth(super.api, Map<String, dynamic>? user) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: user,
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

  Future<void> open(
    WidgetTester tester,
    _FakeApi api,
    Map<String, dynamic>? user,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => _FixedAuth(api, user)),
        ],
        child: const MaterialApp(home: CpVisitsScreen()),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Finder client(String name) =>
      find.textContaining(RegExp(name, caseSensitive: false));

  Future<void> answer(WidgetTester tester, Completer<void> hold) async {
    hold.complete();
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  testWidgets('a partner sees only their own saved visits', (tester) async {
    await open(tester, _FakeApi('Asha Rao'), {'_id': 'p1'});
    expect(client('Asha Rao'), findsWidgets);

    // Another partner on the same phone, before the server answers.
    var hold = Completer<void>();
    await open(tester, _FakeApi('Vikram Shah', hold: hold), {'_id': 'p2'});
    expect(client('Asha Rao'), findsNothing);
    await answer(tester, hold);
    expect(client('Vikram Shah'), findsWidgets);

    // The first one again: the page still opens with their visits at once.
    hold = Completer<void>();
    await open(tester, _FakeApi('Asha Rao', hold: hold), {'id': 'p1'});
    expect(client('Asha Rao'), findsWidgets);
    expect(client('Vikram Shah'), findsNothing);
    await answer(tester, hold);
  });

  testWidgets('the old list for everybody is never shown, and deleted', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'cp_visits_cache': jsonEncode([_visit('Asha Rao')]),
    });
    final hold = Completer<void>();
    await open(tester, _FakeApi('Vikram Shah', hold: hold), {'_id': 'p2'});
    expect(client('Asha Rao'), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('cp_visits_cache'), isFalse);
    await answer(tester, hold);
  });

  testWidgets('nobody known: visits load, nothing is saved', (tester) async {
    await open(tester, _FakeApi('Asha Rao'), null);
    expect(client('Asha Rao'), findsWidgets);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), isEmpty);
  });
}
