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

/// Success Pipeline > the payment on a deal's card. A client who had paid 100%
/// still read "IN PROGRESS": that is the stage of the whole deal, which lasts
/// until the partner's commission is paid out.
class _FakeApi extends ApiClient {
  _FakeApi(this.deal) : super(baseUrl: 'http://localhost');

  final Map<String, dynamic> deal;

  Response _ok(Object data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data, 'summary': const {}},
  );

  @override
  Future<Response> getCpTracker({
    Map<String, dynamic>? queryParameters,
  }) async => _ok([
    {'_id': 't1', 'customerName': 'Asha', 'project': 'Ocean View', ...deal},
  ]);

  @override
  Future<Response> getLeads({Map<String, dynamic>? queryParameters}) async =>
      _ok(const []);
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

  Future<void> pump(WidgetTester t, Map<String, dynamic> deal) async {
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = const Size(360, 914);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_FakeApi(deal))],
        child: MaterialApp(
          theme: M4Theme.lightTheme,
          home: const CpTrackerScreen(embeddedInShell: true),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
      t.takeException(); // the header, in the test font's very wide letters
    }
  }

  /// Whether a verification step is lit: its label is then in full colour.
  bool lit(WidgetTester t, String step) =>
      t.widget<Text>(find.text(step)).style!.color!.a == 1;

  /// The last step stands out: white on solid green.
  bool highlighted(WidgetTester t, String step) =>
      t.widget<Text>(find.text(step)).style!.color == Colors.white;

  const closedDeal = {
    'status': 'In Progress',
    'closed': true,
    'leadStatus': 'CLOSED',
    'closedAt': '2026-12-15T10:00:00.000Z',
    'paymentInitiated': 'Yes',
  };

  testWidgets('a fully paid client reads 100% PAID, not IN PROGRESS', (
    t,
  ) async {
    await pump(t, {
      ...closedDeal,
      'paymentProgress': 100,
      'paymentFromClient': 'Received',
      'paymentFromDeveloperToCP': 'Pending',
    });
    expect(find.text('100% PAID'), findsOneWidget);
    expect(find.text('IN PROGRESS'), findsNothing);
    // Paid in full: INITIATED is gone and CLEARED is highlighted.
    expect(lit(t, 'SETTLED'), isTrue);
    expect(find.text('INITIATED'), findsNothing);
    expect(highlighted(t, 'CLEARED'), isTrue);
  });

  testWidgets('either sign of full payment is enough', (t) async {
    for (final paid in [
      {'paymentProgress': 100},
      {'paymentProgress': '100'},
      {'paymentFromClient': 'Received'},
    ]) {
      await pump(t, {...closedDeal, ...paid});
      expect(find.text('100% PAID'), findsOneWidget, reason: '$paid');
      expect(lit(t, 'SETTLED'), isTrue, reason: '$paid');
      expect(find.text('INITIATED'), findsNothing, reason: '$paid');
      expect(highlighted(t, 'CLEARED'), isTrue, reason: '$paid');
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a part payment shows how much, and is not settled', (t) async {
    await pump(t, {
      ...closedDeal,
      'paymentProgress': 40,
      'paymentFromClient': 'Pending',
    });
    expect(find.text('40% PAID'), findsOneWidget);
    expect(lit(t, 'SETTLED'), isFalse);
    expect(lit(t, 'INITIATED'), isTrue);
    expect(highlighted(t, 'CLEARED'), isFalse);
  });

  testWidgets('without a paid figure the stage is shown as before', (t) async {
    await pump(t, closedDeal);
    expect(find.text('IN PROGRESS'), findsOneWidget);
    expect(lit(t, 'SETTLED'), isFalse);
  });

  testWidgets('a cancelled deal still reads CANCELLED', (t) async {
    await pump(t, {'status': 'Cancelled', 'paymentProgress': 100});
    expect(find.text('CANCELLED'), findsWidgets);
    expect(find.text('100% PAID'), findsNothing);
    expect(find.text('INITIATED'), findsOneWidget);
    expect(highlighted(t, 'CLEARED'), isFalse);
  });

  testWidgets('CLEARED lights up once the commission is paid', (t) async {
    await pump(t, {
      ...closedDeal,
      'status': 'Completed',
      'paymentProgress': 100,
      'paymentFromClient': 'Received',
      'paymentFromDeveloperToCP': 'Settled',
    });
    expect(find.text('100% PAID'), findsOneWidget);
    expect(highlighted(t, 'CLEARED'), isTrue);
  });
}
