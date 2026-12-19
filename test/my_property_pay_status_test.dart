import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/profile/my_property_screen.dart';

/// Customer MY PROPERTIES: an allotted unit shows no PAY STATUS (the website
/// shows none); a unit not yet allotted keeps it, and so does the investor
/// portal, which opens the same page.
class _FakeApi extends ApiClient {
  _FakeApi(this.bookings) : super(baseUrl: 'http://api.example.com');
  final List<Map<String, dynamic>> bookings;

  @override
  Future<Response> getUserBookings() async => Response(
    requestOptions: RequestOptions(path: '/api/user/bookings'),
    statusCode: 200,
    data: {'status': true, 'data': bookings},
  );
}

Map<String, dynamic> _booking(String id, String status, {bool? allocation}) => {
  '_id': id,
  'bookingId': id,
  'status': status,
  'isAllocation': ?allocation,
  'project': {'title': 'Cledor', 'location': 'Mazgaon'},
  'unitNumber': '1102',
  'configuration': '650',
  'floor': '11',
  'paymentProgress': 20,
};

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    Animate.restartOnHotReload = false;
  });

  Future<void> pump(
    WidgetTester t,
    List<Map<String, dynamic>> bookings, {
    bool investor = false,
    bool dark = false,
  }) async {
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = const Size(400, 3000);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_FakeApi(bookings))],
        child: MaterialApp(
          theme: dark ? ThemeData.dark() : ThemeData.light(),
          home: MyPropertyScreen(isInvestor: investor),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  test('allotted rule matches the website', () {
    expect(MyPropertyScreen.isAllotted({'status': 'Allotted'}), isTrue);
    expect(MyPropertyScreen.isAllotted({'status': 'confirmed'}), isTrue);
    expect(
      MyPropertyScreen.isAllotted({'status': 'pending', 'isAllocation': true}),
      isTrue,
    );
    expect(
      MyPropertyScreen.isAllotted({
        'status': 'cancelled',
        'isAllocation': true,
      }),
      isFalse,
    );
    expect(MyPropertyScreen.isAllotted({'status': 'pending'}), isFalse);
    expect(MyPropertyScreen.isAllotted(null), isFalse);
  });

  for (final dark in [false, true]) {
    testWidgets('customer: allotted unit has no PAY STATUS '
        '(${dark ? 'dark' : 'light'})', (t) async {
      await pump(t, [_booking('BK-1', 'ALLOTTED')], dark: dark);
      expect(t.takeException(), isNull);
      expect(find.text('BK-1'), findsOneWidget);
      expect(find.text('DOCUMENTS'), findsOneWidget);
      expect(find.text('PAY STATUS'), findsNothing);
      expect(find.text('PARTIAL'), findsNothing);
      expect(find.text('CUSTOMISE UNIT'), findsOneWidget);
    });
  }

  testWidgets('customer: each card follows its own unit', (t) async {
    await pump(t, [
      _booking('BK-1', 'ALLOTTED'),
      _booking('BK-2', 'pending'),
      _booking('BK-3', 'pending', allocation: true),
    ]);
    expect(t.takeException(), isNull);
    // Only BK-2 (not allotted) keeps it.
    expect(find.text('PAY STATUS'), findsOneWidget);
    expect(find.text('PARTIAL'), findsOneWidget);
  });

  testWidgets('investor portal keeps PAY STATUS', (t) async {
    await pump(t, [_booking('BK-1', 'ALLOTTED')], investor: true);
    expect(t.takeException(), isNull);
    expect(find.text('PAY STATUS'), findsOneWidget);
  });
}
