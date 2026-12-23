import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/custom_views/my_custom_views_screen.dart';

/// MANAGE SELECTION on a flat that can no longer be changed used to show a red
/// toast, and every extra tap queued another one. It now opens one popup.
class _FakeApi extends ApiClient {
  _FakeApi(this.unit) : super(baseUrl: 'http://api.example.com');

  final Map<String, dynamic> unit;

  Response _ok(Object? data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getMyUnits() async => _ok([unit]);

  @override
  Future<Response> getMyCustomViews() async => _ok(const []);

  @override
  Future<Response> getPublicConfig() async => _ok(<String, dynamic>{});
}

const _unit = <String, dynamic>{
  'type': 'Booking',
  'bookingId': '0000000047fbb351',
  'projectId': 'p1',
  'projectName': 'Clédor',
  'unitNumber': '906',
  'config': '1 BHK',
  'customizationStatus': 'SUBMITTED',
  'modificationCount': 2,
};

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
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> open(
    WidgetTester tester,
    Map<String, dynamic> unit, {
    double width = 411,
    double height = 914,
    bool dark = false,
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = Size(width, height);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_FakeApi(unit))],
        child: MaterialApp(
          theme: dark ? M4Theme.darkTheme : M4Theme.lightTheme,
          home: const MyCustomViewsScreen(),
        ),
      ),
    );
    await settle(tester);
    await tester.ensureVisible(find.text('MANAGE SELECTION'));
    await settle(tester);
    // The page itself may overflow with the wide test font.
    tester.takeException();
  }

  final button = find.text('MANAGE SELECTION');

  testWidgets('many fast taps open one popup and no toast', (tester) async {
    await open(tester, _unit);
    for (var i = 0; i < 6; i++) {
      await tester.tap(button, warnIfMissed: false);
    }
    await settle(tester);

    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    Finder inside(String text) =>
        find.descendant(of: find.byType(Dialog), matching: find.text(text));
    for (final text in [
      'Revision Limit Reached',
      'Clédor',
      '906',
      '1 BHK',
      '2 of 2',
    ]) {
      expect(inside(text), findsOneWidget, reason: text);
    }

    // One OK closes it: nothing is waiting behind it.
    await tester.tap(find.text('OK, GOT IT'));
    await settle(tester);
    expect(find.byType(Dialog), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(button, findsOneWidget);

    // And it opens again, also after a tap outside.
    await tester.tap(button);
    await settle(tester);
    await tester.tapAt(const Offset(5, 5));
    await settle(tester);
    expect(find.byType(Dialog), findsNothing);
    await tester.tap(button);
    await settle(tester);
    expect(find.byType(Dialog), findsOneWidget);
  });

  // On a phone the popup's own buttons open right on top of MANAGE SELECTION,
  // so the rest of a burst of taps used to press VIEW HISTORY or OK.
  for (final dy in [-40.0, 0.0, 40.0, 400.0]) {
    testWidgets('a burst of taps ($dy from the button) leaves the popup open', (
      tester,
    ) async {
      await open(tester, _unit);
      final start = tester.getCenter(button);
      await tester.tapAt(start);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 150));
        await tester.tapAt(start + Offset(0, dy));
      }
      await settle(tester);
      expect(find.byType(Dialog), findsOneWidget);
      // Then its buttons work as usual.
      await tester.tap(find.text('VIEW HISTORY'));
      await settle(tester);
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('NO HISTORY FOUND'), findsOneWidget);
    });
  }

  testWidgets('VIEW HISTORY closes the popup and opens the HISTORY tab', (
    tester,
  ) async {
    await open(tester, _unit);
    await tester.tap(button);
    await settle(tester);
    await tester.tap(find.text('VIEW HISTORY'));
    await settle(tester);
    expect(find.byType(Dialog), findsNothing);
    expect(button, findsNothing);
    expect(find.text('NO HISTORY FOUND'), findsOneWidget);
  });

  testWidgets('when the server says the days are over, it gives the '
      'allotment date', (tester) async {
    await open(tester, {
      ..._unit,
      'modificationCount': 1,
      'windowExpired': true,
      'allotmentDate': '2026-01-10T12:00:00',
    });
    await tester.tap(button);
    await settle(tester);
    expect(find.text('Modification Period Ended'), findsOneWidget);
    expect(find.text('10 Jan 2026'), findsOneWidget);
    // No end date worked out by the app: an admin can allow a change later.
    expect(find.text('Period ended'), findsNothing);
    expect(find.text('9 Feb 2026'), findsNothing);
    expect(find.text('Revisions used'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  for (final width in [320.0, 360.0, 411.0, 800.0]) {
    for (final dark in [false, true]) {
      for (final scale in [1.0, 1.6]) {
        testWidgets('fits ${width.toInt()}dp, ${dark ? 'dark' : 'light'}, '
            'text x$scale', (tester) async {
          await open(
            tester,
            {..._unit, 'projectName': 'A Very Long Property Name By M4 Family'},
            width: width,
            // Large text pushes the button out of the first 914.
            height: 1600,
            dark: dark,
            textScale: scale,
          );
          await tester.tap(button);
          await settle(tester);
          expect(tester.takeException(), isNull);
          expect(find.text('OK, GOT IT'), findsOneWidget);
          final card = tester.getRect(
            find
                .descendant(
                  of: find.byType(Dialog),
                  matching: find.byType(Material),
                )
                .first,
          );
          expect(card.left, greaterThanOrEqualTo(28));
          expect(card.right, lessThanOrEqualTo(width - 28));
          expect(card.width, lessThanOrEqualTo(400));
        });
      }
    }
  }
}
