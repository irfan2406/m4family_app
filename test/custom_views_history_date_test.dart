import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/custom_views/my_custom_views_screen.dart';

/// My Custom Views › HISTORY card, LOGGED ON.
///
/// The card wrote the date month first, as the website does (12/15/2026), so
/// 5 March read as "3/5/2026" — 3 May to anyone in India. It now writes the
/// day first with the month in letters (15 DEC 2026), the style of the
/// referral cards, which cannot be read the wrong way round.
class _FakeApi extends ApiClient {
  _FakeApi(this.history) : super(baseUrl: 'http://localhost');

  final List<Map<String, dynamic>> history;

  @override
  Future<Response> getMyUnits() async => Response(
    requestOptions: RequestOptions(path: '/api/customization/my-units'),
    statusCode: 200,
    data: {'status': true, 'data': const []},
  );

  @override
  Future<Response> getMyCustomViews() async => Response(
    requestOptions: RequestOptions(path: '/api/custom-views/my'),
    statusCode: 200,
    data: {'status': true, 'data': history},
  );
}

class _Investor extends AuthNotifier {
  _Investor(super.api) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: {'_id': 'u1', 'role': 'investor'},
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

  Future<void> openHistory(
    WidgetTester tester,
    List<Map<String, dynamic>> history,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 2400);
    addTearDown(tester.view.reset);
    final api = _FakeApi(history);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => _Investor(api)),
        ],
        child: const MaterialApp(home: MyCustomViewsScreen()),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.tap(find.text('HISTORY'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  // Midday UTC, so the day is the same in every Indian / nearby time zone.
  Map<String, dynamic> record(String createdAt) => {
    '_id': '6a9a6a18742c26308828d21b2',
    'status': 'REQUESTED',
    'project': {'title': 'Clédor'},
    'space': 'Master Bedroom, Living Hall',
    'createdAt': createdAt,
  };

  testWidgets('LOGGED ON is day first, month in letters', (tester) async {
    await openHistory(tester, [record('2026-12-15T12:00:00.000Z')]);
    expect(find.text('LOGGED ON'), findsOneWidget);
    expect(find.text('15 DEC 2026'), findsOneWidget);
    expect(find.text('12/15/2026'), findsNothing);
  });

  testWidgets('an early day of the month cannot read as another date', (
    tester,
  ) async {
    await openHistory(tester, [record('2026-03-05T12:00:00.000Z')]);
    expect(find.text('05 MAR 2026'), findsOneWidget);
    expect(find.text('3/5/2026'), findsNothing);
  });

  testWidgets('no date or a broken one still says N/A', (tester) async {
    await openHistory(tester, [
      record('not a date'),
      {...record(''), 'createdAt': null, '_id': '6a9a6a18742c2630882aaaaa1'},
    ]);
    expect(find.text('N/A'), findsNWidgets(2));
  });

  testWidgets('the rest of the card is unchanged', (tester) async {
    await openHistory(tester, [record('2026-12-15T12:00:00.000Z')]);
    expect(find.text('CONFIGURATION'), findsOneWidget);
    expect(find.text('MASTER BEDROOM, LIVING HALL'), findsOneWidget);
    expect(find.text('#8D21B2'), findsOneWidget);
    expect(find.text('REQUESTED'), findsOneWidget);
  });
}
