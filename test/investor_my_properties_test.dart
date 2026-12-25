import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_portfolio_screen.dart';

/// Investor MY PROPERTIES (/investor/portfolio).
///
/// `GET /api/investor/holdings` mixes project stakes (`kind: "stake"`, flat
/// `squareFeet`) with flats the admin allotted (`kind: "unit"`, details nested
/// in `unit`). The screen used to read only flat fields, so every allotted
/// flat showed "—" for its area and unit.
class _FakeApiClient extends ApiClient {
  _FakeApiClient(this.holdings) : super(baseUrl: 'http://localhost');

  final List<dynamic> holdings;

  @override
  Future<Response> getInvestorHoldings() async => Response(
    requestOptions: RequestOptions(path: '/api/investor/holdings'),
    statusCode: 200,
    data: {
      'status': true,
      'data': {'holdings': holdings},
    },
  );
}

Map<String, dynamic> _unit(Map<String, dynamic> extra) => {
  'id': 'abc298d03af',
  'kind': 'unit',
  'status': 'Active',
  'purchaseDate': '2026-12-15T00:00:00.000Z',
  'project': {'id': 'p1', 'title': 'Clédor', 'location': 'Mazgaon'},
  'unit': {'unitNumber': '906', 'floor': 9, 'configuration': '1 BHK', ...extra},
};

const _stake = {
  'id': 'stake1',
  'kind': 'stake',
  'squareFeet': 1250,
  'project': {'title': 'Ocean View', 'location': 'Worli'},
};

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  Future<void> pump(
    WidgetTester tester,
    List<dynamic> holdings, {
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(360, 1600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(_FakeApiClient(holdings)),
        ],
        child: MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: const InvestorPortfolioScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('an allotted flat shows its facts in plain words', (t) async {
    await pump(t, [
      _unit({'carpetArea': 455, 'saleableArea': 700}),
    ]);
    expect(t.takeException(), isNull);
    for (final s in [
      'MY PROPERTIES',
      'Unit',
      '906',
      'Floor',
      '9',
      'Type',
      '1 BHK',
      'Allotted on 15 Dec 2026',
      'ALLOTTED',
      'View property',
    ]) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    expect(find.text('455 sq ft'), findsNWidgets(2)); // total + card
  });

  testWidgets('no yield, ID, dash, italic or PORTFOLIO wording', (t) async {
    await pump(t, [
      _stake,
      _unit({'carpetArea': 455}),
    ]);
    for (final x in t.widgetList<Text>(find.byType(Text))) {
      final s = x.data!.toUpperCase();
      for (final banned in ['YIELD', 'ID:', '—', 'PORTFOLIO', 'PERFORMANCE']) {
        expect(s.contains(banned), isFalse, reason: s);
      }
      expect(x.style?.fontStyle, isNot(FontStyle.italic), reason: s);
    }
  });

  testWidgets('hand-typed and metric areas are read', (t) async {
    await pump(t, [
      _unit({'carpetArea': 0, 'area': '1,250.5 sq. ft.'}),
    ]);
    expect(find.text('1,251 sq ft'), findsNWidgets(2));
    await t.pumpWidget(const SizedBox());
    await pump(t, [
      _unit({'area': '45 m²'}),
    ]);
    expect(find.text('484 sq ft'), findsNWidgets(2));
  });

  testWidgets('no recorded area: the area is simply left out', (t) async {
    await pump(t, [_unit(const {})]);
    expect(find.text('906'), findsOneWidget);
    expect(find.text('Total area'), findsNothing);
    expect(find.text('Area'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('stakes add up with units; split shows from two on', (t) async {
    await pump(t, [
      _unit({'carpetArea': 455}),
    ]);
    expect(find.text('AREA BY PROPERTY'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await pump(t, [
      _stake,
      _unit({'tower': 'A', 'wing': 'B', 'floor': 0, 'carpetArea': 750}),
    ]);
    expect(find.text('2,000 sq ft'), findsOneWidget);
    expect(find.text('Project stake'), findsOneWidget);
    expect(find.text('Ground'), findsOneWidget);
    expect(find.text('Mazgaon · Tower\u00A0A · Wing\u00A0B'), findsOneWidget);
    expect(find.text('AREA BY PROPERTY'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  // Two flats in Clédor listed CLÉDOR twice under AREA BY PROPERTY (Dec 24).
  testWidgets('area by property: one row per property, flats added up', (
    t,
  ) async {
    Map<String, dynamic> flat(String no, num area) => {
      ..._unit({'carpetArea': area}),
      'id': 'unit$no',
      'unit': {'unitNumber': no, 'floor': 9, 'carpetArea': area},
    };

    // Both flats in one property: no split to show, as with one flat.
    await pump(t, [flat('1201', 600), flat('906', 455)]);
    expect(find.text('Unit 1201'), findsNothing); // the cards stay per flat
    expect(find.text('1201'), findsOneWidget);
    expect(find.text('906'), findsOneWidget);
    expect(find.text('AREA BY PROPERTY'), findsNothing);
    await t.pumpWidget(const SizedBox());

    // Two flats in Clédor and a stake in Ocean View: two rows.
    await pump(t, [flat('1201', 600), _stake, flat('906', 455)]);
    expect(find.text('AREA BY PROPERTY'), findsOneWidget);
    // Each name: once per card above, then ONE area row (it was one per flat).
    expect(find.text('CLÉDOR'), findsNWidgets(2 + 1));
    expect(find.text('OCEAN VIEW'), findsNWidgets(1 + 1));
    // 600 + 455 = 1,055 of 2,305 → 46%; 1,250 → 54%.
    expect(find.text('1,055 sq ft · 46%'), findsOneWidget);
    expect(find.text('1,250 sq ft · 54%'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());

    // A stake in Clédor sent without the property's id still joins the
    // Clédor row: 600 + 400 = 1,000 of 2,250 → 44%; Ocean View 1,250 → 56%.
    await pump(t, [
      flat('1201', 600),
      {
        'id': 'stake2',
        'kind': 'stake',
        'squareFeet': 400,
        'project': {'title': 'Clédor', 'location': 'Mazgaon'},
      },
      _stake,
    ]);
    expect(find.text('1,000 sq ft · 44%'), findsOneWidget);
    expect(find.text('1,250 sq ft · 56%'), findsOneWidget);
    expect(find.text('CLÉDOR'), findsNWidgets(2 + 1));
    expect(t.takeException(), isNull);
  });

  testWidgets('three properties fit on one screen', (t) async {
    const size = Size(411, 914); // the moto g45
    await pump(t, [
      for (var i = 0; i < 3; i++)
        _unit({'unitNumber': '90$i', 'carpetArea': 1455}),
    ]);
    t.view.physicalSize = size;
    await t.pump();
    expect(t.takeException(), isNull);
    // 30 for the phone's status bar, which the test screen does not have.
    expect(
      t.getRect(find.text('View property').last).bottom,
      lessThan(size.height - 30),
    );
  });

  testWidgets('long names and large text never overflow', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final long = _unit({
      'unitNumber': 'PH-1204',
      'tower': 'Tower East',
      'configuration': '4.5 BHK Duplex',
      'carpetArea': 12455,
    });
    long['project'] = {
      'id': 'p1',
      'title': 'Skyline Heights Premium Residences',
      'location': 'Mazgaon, South Mumbai',
    };
    await pump(t, [long]);
    expect(t.takeException(), isNull);
  });

  testWidgets('tapping anywhere on the card opens that project', (t) async {
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = const Size(360, 1600);
    addTearDown(t.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const InvestorPortfolioScreen()),
        GoRoute(
          path: '/investor/projects/:id',
          builder: (_, s) => Text('project ${s.pathParameters['id']}'),
        ),
      ],
    );
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(
            _FakeApiClient([_unit(const {})]),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('906'));
    await t.pumpAndSettle();
    expect(find.text('project p1'), findsOneWidget);
  });

  for (final b in Brightness.values) {
    testWidgets('no gold anywhere (${b.name})', (t) async {
      await pump(t, [
        _stake,
        _unit({'carpetArea': 450}),
      ], brightness: b);
      bool gold(Color? c) =>
          c != null &&
          c.withValues(alpha: 1).toARGB32() == M4Theme.gold.toARGB32();
      for (final i in t.widgetList<Icon>(find.byType(Icon))) {
        expect(gold(i.color), isFalse, reason: '${i.icon}');
      }
      for (final x in t.widgetList<Text>(find.byType(Text))) {
        expect(gold(x.style?.color), isFalse, reason: x.data);
      }
      for (final c in t.widgetList<Container>(find.byType(Container))) {
        final d = c.decoration;
        expect(gold(c.color), isFalse);
        if (d is BoxDecoration) expect(gold(d.color), isFalse);
      }
    });
  }
}
