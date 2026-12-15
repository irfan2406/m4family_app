import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_visits_screen.dart';
import 'package:m4_mobile/presentation/widgets/m4_filter_dropdown.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _long = 'Skyline Heights Premium Residences Tower East';

/// Partner visits > the property filter beside the search field.
///
/// Page 1 holds four properties, page 2 only Clédor: the old DropdownButton
/// crashed when the chosen property was missing from the next page.
class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://localhost');

  Response _ok(dynamic data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  Map<String, dynamic> _visit(int n, String property) => {
    '_id': '6b000000000000000000000$n',
    'clientName': 'Client $n',
    'visitDate': '2026-12-16T00:00:00.000Z',
    'status': 'INTERESTED',
    'project': {'title': property},
    'projectId': {'title': property},
    'projectName': property,
  };

  @override
  Future<Response> getCpVisits({int page = 1, int limit = 10}) async => _ok({
    'visits': page == 1
        ? [
            _visit(1, 'SKAI'),
            _visit(2, 'Ocean View'),
            _visit(3, 'Clédor'),
            _visit(4, _long),
          ]
        : [_visit(5, 'Clédor')],
    'page': page,
    'totalPages': 2,
  });

  @override
  Future<Response> getCpBookings() async => _ok(const []);
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> pump(
    WidgetTester t, {
    double width = 800,
    Brightness brightness = Brightness.light,
  }) async {
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = Size(width, 4000);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_FakeApi())],
        child: MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: const CpVisitsScreen(),
        ),
      ),
    );
    await settle(t);
  }

  final pill = find.byType(M4FilterDropdown<String>);
  Finder onPill(String s) => find.descendant(of: pill, matching: find.text(s));
  Finder inMenu(String s) => find.descendant(
    of: find.byType(PopupMenuItem<String>),
    matching: find.text(s),
  );

  testWidgets('lists every property, marks the choice and filters', (t) async {
    await pump(t);
    expect(onPill('ALL PROPERTIES'), findsOneWidget);
    expect(find.text('CLIENT 1'), findsOneWidget);
    expect(find.text('CLIENT 2'), findsOneWidget);

    await t.tap(pill);
    await settle(t);
    expect(find.text('FILTER BY PROPERTY'), findsOneWidget);
    // The open card sits just below the pill, which lines up with the search.
    expect(
      t.getRect(find.byType(PopupMenuItem<String>).first).top,
      greaterThan(t.getRect(pill).bottom + 8),
    );
    expect(t.getSize(pill).height, 48);
    for (final s in ['ALL PROPERTIES', 'SKAI', 'OCEAN VIEW', 'CLÉDOR']) {
      expect(inMenu(s), findsOneWidget, reason: s);
    }
    expect(
      find.descendant(
        of: find.byType(PopupMenuItem<String>),
        matching: find.byIcon(LucideIcons.check),
      ),
      findsOneWidget,
    );

    await t.tap(inMenu('OCEAN VIEW'));
    await settle(t);
    expect(onPill('OCEAN VIEW'), findsOneWidget);
    expect(find.text('CLIENT 2'), findsOneWidget);
    expect(find.text('CLIENT 1'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('a page without the chosen property keeps the filter', (t) async {
    await pump(t);
    await t.tap(pill);
    await settle(t);
    await t.tap(inMenu('SKAI'));
    await settle(t);
    await t.tap(find.byIcon(LucideIcons.chevronRight).last);
    await settle(t);
    expect(t.takeException(), isNull);
    expect(onPill('SKAI'), findsOneWidget);

    await t.tap(pill);
    await settle(t);
    await t.tap(inMenu('ALL PROPERTIES'));
    await settle(t);
    expect(find.text('CLIENT 5'), findsOneWidget);
  });

  for (final w in [320.0, 360.0, 411.0]) {
    for (final b in Brightness.values) {
      testWidgets('a long name never squeezes the row ($w ${b.name})', (
        t,
      ) async {
        await pump(t, width: w, brightness: b);
        t.takeException(); // other rows, in the wide test font
        await t.tap(pill);
        await settle(t);
        await t.tap(inMenu(_long.toUpperCase()));
        await settle(t);
        final box = t.getRect(pill);
        expect(box.right, lessThanOrEqualTo(w - 20 + 0.1));
        expect(box.width, lessThanOrEqualTo((w - 40) * 0.54 + 0.1));
        expect(
          t.getSize(find.byType(TextField).first).width,
          greaterThan(w * 0.3),
        );
      });
    }
  }
}
