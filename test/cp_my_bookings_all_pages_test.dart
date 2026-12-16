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
import 'package:m4_mobile/presentation/screens/cp/cp_my_bookings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Partner > Client Bookings showed only the server's first page.
class _FakeApi extends ApiClient {
  _FakeApi(this.count, {this.prefix = 'Client'})
    : super(baseUrl: 'http://localhost');

  int count;
  final String prefix;
  final pages = <int>[];

  /// How many of the next page requests fail.
  int failures = 0;
  bool firstTimesOut = false;
  Completer<void>? holdPages;

  Response _page(int page, int limit) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {
      'status': true,
      'data': {
        'bookings': [
          for (var i = (page - 1) * limit + 1; i <= page * limit; i++)
            if (i <= count)
              {
                '_id': '$prefix$i',
                'name': '$prefix $i',
                'project': {'title': i > 5 ? 'Late Tower' : 'Early Tower'},
              },
        ],
        'totalPages': (count / limit).ceil(),
      },
    },
  );

  @override
  Future<Response> getCpBookings() async {
    if (firstTimesOut) {
      firstTimesOut = false;
      throw TimeoutException('cold start');
    }
    return _page(1, 5);
  }

  @override
  Future<Response> getCpBookingsPage(int page, {int limit = 50}) async {
    pages.add(page);
    await holdPages?.future;
    if (failures > 0) {
      failures--;
      throw Exception('offline');
    }
    return _page(page, limit < 10 ? limit : 10);
  }
}

class _FixedAuth extends AuthNotifier {
  _FixedAuth(super.api, String id) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: {'_id': id, 'role': 'cp'},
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

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> open(
    WidgetTester tester,
    _FakeApi api, {
    String partner = 'p1',
  }) async {
    tester.view.devicePixelRatio = 1.0;
    // Tall enough for every card of the lazy list.
    tester.view.physicalSize = const Size(900, 16000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => _FixedAuth(api, partner)),
        ],
        child: const MaterialApp(home: CpMyBookingsScreen()),
      ),
    );
    await settle(tester);
  }

  List<String> clients(WidgetTester tester) => tester
      .widgetList<Text>(find.textContaining(RegExp(r'^(CLIENT|OTHER) \d+$')))
      .map((t) => t.data!)
      .toList();
  List<String> upTo(int n) => [for (var i = 1; i <= n; i++) 'CLIENT $i'];

  testWidgets('every booking is listed, once, in order', (tester) async {
    final api = _FakeApi(23);
    await open(tester, api);
    expect(clients(tester), upTo(23));
    expect(api.pages, [1, 2, 3]);
  });

  testWidgets('one page only: no further requests', (tester) async {
    final api = _FakeApi(4);
    await open(tester, api);
    expect(clients(tester), upTo(4));
    expect(api.pages, isEmpty);
  });

  testWidgets('search and the property filter cover the later ones', (
    tester,
  ) async {
    await open(tester, _FakeApi(12));
    final filter = tester.widget<DropdownButton<String>>(
      find.byType(DropdownButton<String>),
    );
    expect(filter.items!.map((i) => i.value), [
      'All Properties',
      'Early Tower',
      'Late Tower',
    ]);
    await tester.enterText(find.byType(TextField), 'client 11');
    await settle(tester);
    expect(clients(tester), ['CLIENT 11']);
  });

  testWidgets('the first page shows while the rest is loading', (tester) async {
    final api = _FakeApi(12)..holdPages = Completer<void>();
    await open(tester, api);
    expect(clients(tester), upTo(5));
    api.holdPages!.complete();
    await settle(tester);
    expect(clients(tester), upTo(12));
  });

  testWidgets('one hiccup is tried again; a lost page takes nothing away', (
    tester,
  ) async {
    await open(tester, _FakeApi(23)..failures = 1);
    expect(clients(tester), upTo(23));

    // Reopened offline after the first page: the saved ones stay.
    await open(tester, _FakeApi(23)..failures = 99);
    expect(clients(tester), upTo(23));
  });

  testWidgets('a slow first answer is asked for again', (tester) async {
    await open(tester, _FakeApi(12)..firstTimesOut = true);
    expect(clients(tester), upTo(12));
  });

  testWidgets("another partner never sees the last one's clients", (
    tester,
  ) async {
    // Saved by an earlier version, for whoever was signed in.
    SharedPreferences.setMockInitialValues({
      'cp_bookings_cache': jsonEncode([
        {'_id': 'x', 'name': 'Other 99'},
      ]),
    });
    final api = _FakeApi(23)..failures = 99;
    await open(tester, api);
    expect(clients(tester), upTo(5));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('cp_bookings_cache'), isNull);

    await open(
      tester,
      _FakeApi(7, prefix: 'Other')..failures = 99,
      partner: 'p2',
    );
    expect(clients(tester), [for (var i = 1; i <= 5; i++) 'OTHER $i']);
  });
}
