import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_tracker_leads_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_tracker_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_visits_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Partner > Success Pipeline > VISITS lists every status together, and all
/// the badges used to share the page's one dark green.
class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://localhost');

  @override
  Future<Response> getCpVisits({int page = 1, int limit = 10}) async =>
      Response(
        requestOptions: RequestOptions(path: '/'),
        statusCode: 200,
        data: {
          'status': true,
          'data': {
            'visits': [
              for (final s in ['INTERESTED', 'NOT_INTERESTED', 'CLOSED'])
                {'_id': s, 'clientName': 'Client $s', 'status': s},
            ],
          },
        },
      );
}

class _FakeTrackerApi extends _FakeApi {
  @override
  Future<Response> getCpTracker({
    Map<String, dynamic>? queryParameters,
  }) async => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {
      'status': true,
      'data': [
        {'_id': 't1', 'clientName': 'Irfan', 'leadStatus': 'CLOSED'},
      ],
    },
  );

  @override
  Future<Response> getLeads({Map<String, dynamic>? queryParameters}) async =>
      Response(
        requestOptions: RequestOptions(path: '/'),
        statusCode: 200,
        data: {'status': true, 'data': const []},
      );

  @override
  Future<Response> getCpBookings({int page = 1, int limit = 20}) async =>
      Response(
        requestOptions: RequestOptions(path: '/'),
        statusCode: 200,
        data: {
          'status': true,
          'data': {'bookings': const []},
        },
      );
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (max(la, lb) + 0.05) / (min(la, lb) + 0.05);
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  for (final dark in [false, true]) {
    testWidgets('${dark ? 'dark' : 'light'}: each status has its own colour, '
        'the same on the list and on the details', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(411, 900);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiClientProvider.overrideWithValue(_FakeApi())],
          child: MaterialApp(
            theme: dark ? M4Theme.darkTheme : M4Theme.lightTheme,
            home: const CpTrackerLeadsScreen(category: CpLeadCategory.visits),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Color badge(String text) =>
          tester.widget<Text>(find.text(text)).style!.color!;
      final surface = Theme.of(
        tester.element(find.byType(CpTrackerLeadsScreen)),
      ).colorScheme.surface;

      final colors = {
        for (final s in ['INTERESTED', 'NOT INTERESTED', 'CLOSED']) s: badge(s),
      };
      expect(colors.values.toSet(), hasLength(3));
      for (final MapEntry(:key, :value) in colors.entries) {
        expect(_contrast(value, surface), greaterThan(3), reason: key);
      }

      for (final s in colors.keys) {
        await tester.tap(find.text(s));
        await tester.pumpAndSettle();
        expect(find.text('LEAD DETAILS'), findsOneWidget);
        expect(badge(s), colors[s]);
        await tester.tap(find.byTooltip('Back').last);
        await tester.pumpAndSettle();
      }
    });
  }

  Future<void> pump(WidgetTester tester, Widget home) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(900, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_FakeTrackerApi())],
        child: MaterialApp(theme: M4Theme.lightTheme, home: home),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  testWidgets('Visit Tracking uses the same colours', (tester) async {
    await pump(tester, const CpVisitsScreen());
    Iterable<Color?> colors(String text) =>
        tester.widgetList<Text>(find.text(text)).map((t) => t.style?.color);
    expect(colors('INTERESTED'), contains(CpLeadStatusColors.interested));
    expect(
      colors('NOT INTERESTED'),
      contains(CpLeadStatusColors.notInterested),
    );
    expect(colors('CLOSED / BOOKING'), contains(CpLeadStatusColors.closed));
  });

  testWidgets('the Success Pipeline card uses the same Closed colour', (
    tester,
  ) async {
    await pump(tester, const CpTrackerScreen(embeddedInShell: true));
    expect(
      tester.widgetList<Text>(find.text('CLOSED')).map((t) => t.style?.color),
      contains(CpLeadStatusColors.closed),
    );
    expect(
      tester
          .widgetList<Icon>(find.byIcon(LucideIcons.checkCircle2))
          .map((i) => i.color),
      contains(CpLeadStatusColors.closed),
    );
  });
}
