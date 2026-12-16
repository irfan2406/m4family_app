import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_tracker_screen.dart';

/// Success Pipeline > a deal's card. "PAYMENT IN PROGRESS" and "CLOSED ON
/// DEC 15, 2026" were wider than their half of the card and ran out of it,
/// under Flutter's overflow stripes.
class _FakeApi extends ApiClient {
  _FakeApi(this.payment) : super(baseUrl: 'http://localhost');

  final String payment;

  @override
  Future<Response> getCpTracker({
    Map<String, dynamic>? queryParameters,
  }) async => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {
      'status': true,
      'data': [
        {
          '_id': 't1',
          'customerName': 'Asha',
          'project': 'Ocean View',
          'config': '2.5 BHK Duplex',
          'visits': 47, // not a day of the calendar below
          'status': payment,
          'closed': true,
          'closedAt': '2026-12-15T10:00:00.000Z',
          'paymentInitiated': 'Yes',
        },
      ],
      'summary': const {},
    },
  );

  @override
  Future<Response> getLeads({Map<String, dynamic>? queryParameters}) async =>
      Response(
        requestOptions: RequestOptions(path: '/'),
        statusCode: 200,
        data: const {'status': true, 'data': []},
      );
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

  Future<void> pump(
    WidgetTester t,
    String payment,
    double width, {
    bool dark = false,
  }) async {
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = Size(width, 914);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_FakeApi(payment))],
        child: MaterialApp(
          theme: dark ? M4Theme.darkTheme : M4Theme.lightTheme,
          home: const CpTrackerScreen(embeddedInShell: true),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
      t.takeException(); // the header, in the test font's very wide letters
    }
  }

  for (final width in [360.0, 411.0]) {
    for (final payment in ['In Progress', 'Completed', 'Pending']) {
      testWidgets('$payment stays inside the card ($width)', (t) async {
        await pump(t, payment, width);
        // Page, card and box padding, with their hairline borders.
        final right = width - 20 - 20 - 14;
        for (final s in ['47', payment.toUpperCase(), 'DEC 15, 2026']) {
          final value = t.getRect(find.text(s).last);
          expect(value.right, lessThanOrEqualTo(right), reason: s);
          expect(value.width, greaterThan(0), reason: s);
        }
        // Both columns start their rows on the same line.
        expect(
          t.getRect(find.text('UNIT')).top,
          moreOrLessEquals(t.getRect(find.text('VISITS').last).top),
        );
        // Each value clears its label.
        expect(
          t.getRect(find.text('DEC 15, 2026')).left,
          greaterThan(t.getRect(find.text('CLOSED ON')).right),
        );
        expect(
          t.getRect(find.text('2.5 BHK DUPLEX')).right,
          lessThan(t.getRect(find.text('CLOSED ON')).left),
        );
      });
    }
  }
}
