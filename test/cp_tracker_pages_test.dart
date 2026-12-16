import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_tracker_leads_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_tracker_screen.dart';

/// CP portal > Success Pipeline: each tile opens a full page (it used to be a
/// popup), and every lead on those pages opens its details.
class _FakeApiClient extends ApiClient {
  _FakeApiClient() : super(baseUrl: 'http://localhost');

  bool fail = false;

  /// What the leads list was asked for.
  final leadQueries = <Map<String, dynamic>>[];

  Response _ok(Map<String, dynamic> body) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, ...body},
  );

  @override
  Future<Response> getCpTracker({
    Map<String, dynamic>? queryParameters,
  }) async => _ok({
    'data': const [],
    'summary': {
      'leadCounts': {
        'visits': 2,
        'interested': 1,
        'notInterested': 1,
        'closed': 2,
      },
    },
  });

  @override
  Future<Response> getCpVisits({int page = 1, int limit = 10}) async {
    if (fail) throw Exception('offline');
    return _ok({
      'data': {
        'visits': [
          {
            '_id': '70b1a0f1c2d3e4f5a6b7c8d1',
            'clientName': 'Visit One',
            'clientPhone': '9000000001',
            'projectId': {'title': 'SKAI'},
            'status': 'INTERESTED',
            'visitType': 'Site Visit',
            'visitDate': '2026-12-12T10:00:00.000Z',
            'visitTime': '3:30 PM',
            'employeeName': 'Meera',
            'notes': 'Wants a sea view.',
          },
          {
            '_id': '70b1a0f1c2d3e4f5a6b7c8d2',
            'clientName': 'Visit Two',
            'projectId': '68b1a0f1c2d3e4f5a6b7c8d9',
            'status': 'NEW',
          },
        ],
      },
    });
  }

  @override
  Future<Response> getLeads({Map<String, dynamic>? queryParameters}) async {
    if (fail) throw Exception('offline');
    leadQueries.add({...?queryParameters});
    final want = queryParameters?['status'];
    final leads = [
      {
        'name': 'Asha Interested',
        'phone': '9000000002',
        'email': 'asha@example.com',
        'project': 'SKAI',
        'leadStatus': 'INTERESTED',
      },
      {
        'name': 'Ravi Declined With A Very Long Name That Must Not Overflow',
        'phone': '9000000003',
        'project': 'OCEAN VIEW',
        'leadStatus': 'NOT_INTERESTED',
      },
      {
        // Closed and booked: `status` has moved on to "converted".
        'name': 'Kabir Closed',
        'phone': '9000000004',
        'project': 'SKAI',
        'status': 'converted',
        'closed': true,
        'closedAt': '2026-12-10T10:00:00.000Z',
      },
      {
        // Closed too, but the record itself does not say so.
        'name': 'Dev Booked',
        'project': 'SKAI',
        'status': 'converted',
      },
    ];
    bool isIn(Map l) => switch (want) {
      null => true,
      'CLOSED' => l['status'] == 'converted',
      _ => l['leadStatus'] == want,
    };
    return _ok({'data': leads.where(isIn).toList()});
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

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  late List<String> errors;
  late void Function(FlutterErrorDetails)? original;

  /// Closes the app and fails on any error the new pages raised.
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    FlutterError.onError = original;
    expect(
      errors.where((e) => !e.contains('/cp_tracker_screen.dart:')),
      isEmpty,
    );
  }

  Future<_FakeApiClient> pumpTracker(
    WidgetTester tester, {
    double width = 360,
    bool dark = false,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = Size(width, 800);
    addTearDown(tester.view.reset);
    // The test font is far wider than the app's, so the tracker's own header
    // can overflow here; only the new pages are judged (see [finish]).
    errors = [];
    original = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d.toString());
    final api = _FakeApiClient();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: MaterialApp(
          theme: dark ? M4Theme.darkTheme : M4Theme.lightTheme,
          home: const CpTrackerScreen(embeddedInShell: true),
        ),
      ),
    );
    await settle(tester);
    return api;
  }

  Future<void> back(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Back').last);
    await settle(tester);
  }

  /// tile label -> the names its page must list.
  const pages = {
    'VISITS': ['VISIT ONE', 'VISIT TWO'],
    'INTERESTED': ['ASHA INTERESTED'],
    'NOT INTERESTED': [
      'RAVI DECLINED WITH A VERY LONG NAME THAT MUST NOT OVERFLOW',
    ],
    'CLOSED': ['KABIR CLOSED', 'DEV BOOKED'],
  };

  for (final width in [320.0, 360.0, 411.0]) {
    for (final dark in [false, true]) {
      testWidgets('${width.toInt()}dp ${dark ? 'dark' : 'light'}: every tile '
          'opens its own page and every lead on it opens', (tester) async {
        await pumpTracker(tester, width: width, dark: dark);

        for (final MapEntry(key: tile, value: names) in pages.entries) {
          await tester.tap(find.text(tile));
          await settle(tester);

          // A page, not a popup: it covers the tracker from edge to edge.
          expect(find.byType(BottomSheet), findsNothing);
          expect(find.byType(CpTrackerLeadsScreen), findsOneWidget);
          expect(
            tester.getSize(find.byType(CpTrackerLeadsScreen)),
            Size(width, 800),
          );
          expect(find.byType(CpTrackerScreen), findsNothing);
          expect(find.text('${names.length}'), findsOneWidget);
          expect(find.text('CONVERTED'), findsNothing);

          for (final name in names) {
            await tester.tap(find.text(name));
            await settle(tester);
            expect(find.byType(CpLeadDetailScreen), findsOneWidget);
            expect(find.text('LEAD DETAILS'), findsOneWidget);
            expect(find.text(name), findsOneWidget);
            await back(tester);
            expect(find.byType(CpLeadDetailScreen), findsNothing);
            expect(find.byType(CpTrackerLeadsScreen), findsOneWidget);
          }

          await back(tester);
          expect(find.byType(CpTrackerLeadsScreen), findsNothing);
          expect(find.text('SUCCESS PIPELINE'), findsOneWidget);
        }
        await finish(tester);
      });
    }
  }

  testWidgets('details show what the record has and skip what it lacks', (
    tester,
  ) async {
    await pumpTracker(tester);
    await tester.tap(find.text('VISITS'));
    await settle(tester);
    await tester.tap(find.text('VISIT ONE'));
    await settle(tester);
    for (final t in [
      '9000000001',
      'SKAI',
      'Site Visit',
      'Dec 12, 2026',
      '3:30 PM',
      'Meera',
      'Wants a sea view.',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.text('EMAIL'), findsNothing);
    expect(find.text('CLOSED ON'), findsNothing);

    // The second visit has almost nothing: no empty sections, and a bare
    // database id is never shown as the property.
    await back(tester);
    await tester.tap(find.text('VISIT TWO'));
    await settle(tester);
    expect(find.text('General'), findsOneWidget);
    expect(find.text('CONTACT'), findsNothing);
    expect(find.text('NOTES'), findsNothing);

    await back(tester);
    await back(tester);
    await tester.tap(find.text('CLOSED'));
    await settle(tester);
    await tester.tap(find.text('KABIR CLOSED'));
    await settle(tester);
    expect(find.text('CLOSED'), findsOneWidget);
    expect(find.text('CONVERTED'), findsNothing);
    expect(find.text('Dec 10, 2026'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('each list is the one the server gives for that status', (
    tester,
  ) async {
    final api = await pumpTracker(tester);
    for (final (tile, status) in [
      ('INTERESTED', 'INTERESTED'),
      ('NOT INTERESTED', 'NOT_INTERESTED'),
      ('CLOSED', 'CLOSED'),
    ]) {
      api.leadQueries.clear();
      await tester.tap(find.text(tile));
      await settle(tester);
      expect(api.leadQueries, [
        {'status': status, 'limit': 100},
      ]);
      await back(tester);
    }
    await finish(tester);
  });

  testWidgets('a failed load says so, and pulling down recovers', (
    tester,
  ) async {
    final api = await pumpTracker(tester);
    api.fail = true;
    await tester.tap(find.text('INTERESTED'));
    await settle(tester);
    final error = find.text('Could not load records. Pull down to retry.');
    expect(error, findsOneWidget);

    api.fail = false;
    await tester.fling(error, const Offset(0, 400), 1000);
    await settle(tester);
    await settle(tester);
    expect(error, findsNothing);
    expect(find.text('ASHA INTERESTED'), findsOneWidget);
    await finish(tester);
  });
}
