import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_visits_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Partner Visits: a visits list that takes longer than 15 s is retried once.
/// If the partner has left the page by then, the retry must stop quietly. It
/// used to call setState on the closed page ("setState() called after
/// dispose()").
class _SlowApi extends ApiClient {
  _SlowApi() : super(baseUrl: 'http://localhost');

  int visitCalls = 0;

  @override
  Future<Response> getCpVisits({int page = 1, int limit = 10}) {
    visitCalls++;
    return Completer<Response>().future; // the server never answers
  }

  @override
  Future<Response> getCpBookings() async => Response(
    requestOptions: RequestOptions(path: '/api/cp/bookings'),
    statusCode: 200,
    data: {
      'status': true,
      'data': {'bookings': const [], 'page': 1, 'totalPages': 1},
    },
  );
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<_SlowApi> open(WidgetTester t) async {
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = const Size(411, 914);
    addTearDown(t.view.reset);
    final api = _SlowApi();
    await t.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: const MaterialApp(home: CpVisitsScreen()),
      ),
    );
    await t.pump(const Duration(seconds: 1));
    expect(api.visitCalls, 1);
    return api;
  }

  testWidgets('leaving the page before the retry: no error, no retry', (
    t,
  ) async {
    final api = await open(t);
    // The partner leaves while the first request is still waiting.
    await t.pumpWidget(const SizedBox());
    // Past the 15 s limit, when the retry would start.
    await t.pump(const Duration(seconds: 16));
    expect(t.takeException(), isNull);
    expect(api.visitCalls, 1);
  });

  testWidgets('while the page is open, a slow list is still retried once', (
    t,
  ) async {
    final api = await open(t);
    await t.pump(const Duration(seconds: 16));
    expect(api.visitCalls, 2);
    await t.pump(const Duration(seconds: 16));
    expect(api.visitCalls, 2);
    expect(t.takeException(), isNull);
    expect(find.textContaining('Taking longer than usual'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
