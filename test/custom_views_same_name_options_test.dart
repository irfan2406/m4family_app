import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/utils/selection_display.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/custom_views_provider.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';
import 'package:m4_mobile/presentation/screens/custom_views/custom_views_screen.dart';

/// CHOOSE MATERIALS with several options of the same name.
///
/// The admin named all four tiles "Tiles" (codes 001-004). The wizard matched
/// the chosen option by name, so picking one ticked all four.
class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://localhost');

  @override
  Future<Response> getMyUnits() async => Response(
    requestOptions: RequestOptions(path: '/api/customization/my-units'),
    statusCode: 200,
    data: {
      'status': true,
      'data': [
        {'type': 'Booking', 'bookingId': 'b1', 'projectId': 'p1'},
      ],
    },
  );
}

Map<String, dynamic> _tile(int n) => {
  '_id': 'tile$n',
  'name': 'Tiles',
  'materialType': 'Tiles',
  'materialCode': '00$n',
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

  testWidgets('picking one tile ticks only that tile', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(_FakeApi()),
          projectsProvider.overrideWith(
            (ref) async => const [
              {'_id': 'p1', 'title': 'Clédor'},
            ],
          ),
          customizationOptionsProvider.overrideWith(
            (ref) async => [
              {
                '_id': 'cat',
                'title': 'Tiles ',
                'options': [for (var n = 1; n <= 4; n++) _tile(n)],
              },
            ],
          ),
          customViewsConfigProvider.overrideWith((ref) async => null),
          customViewsStepProvider.overrideWith((ref) => 1),
          customViewsBookingIdProvider.overrideWith((ref) => 'b1'),
          customViewsProjectProvider.overrideWith((ref) => 'p1'),
        ],
        child: const MaterialApp(home: CustomViewsScreen()),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    final card = find.ancestor(
      of: find.text('002'),
      matching: find.byType(GestureDetector),
    );
    Finder ticksIn(String code) => find.descendant(
      of: find
          .ancestor(of: find.text(code), matching: find.byType(GestureDetector))
          .first,
      matching: find.byIcon(LucideIcons.check),
    );
    void expectOnly(String chosen) {
      for (final code in ['001', '002', '003', '004']) {
        expect(
          ticksIn(code),
          code == chosen ? findsOneWidget : findsNothing,
          reason: code,
        );
      }
    }

    expectOnly('none');
    await tester.ensureVisible(find.text('002'));
    await tester.tap(card.first);
    await tester.pump();
    expectOnly('002');

    // Choosing another moves the tick; what is stored is the tapped tile.
    await tester.tap(find.text('004'));
    await tester.pump();
    expectOnly('004');
    final container = ProviderScope.containerOf(
      tester.element(find.byType(CustomViewsScreen)),
    );
    final rooms = container.read(customViewsSelectionsProvider);
    expect((rooms.values.single as Map)['cat']['_id'], 'tile4');
  });

  testWidgets('Finalise shows which tile by its code, without overflow', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(360, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(_FakeApi()),
          projectsProvider.overrideWith(
            (ref) async => const [
              {'_id': 'p1', 'title': 'Clédor'},
            ],
          ),
          customizationOptionsProvider.overrideWith(
            (ref) async => [
              {'_id': 'cat', 'title': 'Tiles', 'options': const []},
            ],
          ),
          customViewsConfigProvider.overrideWith((ref) async => null),
          customViewsStepProvider.overrideWith((ref) => 2),
          customViewsBookingIdProvider.overrideWith((ref) => 'b1'),
          customViewsProjectProvider.overrideWith((ref) => 'p1'),
          customViewsSelectionsProvider.overrideWith(
            (ref) => {
              'Guest Suite': {'cat': _tile(3)},
              'Kitchen': {
                'cat': {
                  '_id': 'x',
                  'name': 'Taupe marble with golden veining, honed finish',
                  'materialCode': 'TM-9',
                },
              },
            },
          ),
        ],
        child: const MaterialApp(home: CustomViewsScreen()),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('GUEST SUITE / TILES'), findsOneWidget);
    expect(find.text('TILES · 003'), findsOneWidget);
    expect(find.textContaining('HONED FINISH · TM-9'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('History and log rows carry the code', () {
    final rows = buildSelectionRows(
      {
        'space': 'Guest Suite',
        'Guest Suite': {'cat': _tile(3)},
        'cat': _tile(1),
      },
      {'cat': 'Tiles'},
    );
    expect(rows.map((r) => r.label), ['Guest Suite → Tiles', 'Tiles']);
    expect(rows.map((r) => r.materialWithCode), ['Tiles · 003', 'Tiles · 001']);
    expect(rows.first.material, 'Tiles');
  });

  test('no code, or a code already in the name, adds nothing', () {
    expect(withMaterialCode('Oak', const {}), 'Oak');
    expect(withMaterialCode('Oak', const {'materialCode': ' '}), 'Oak');
    expect(
      withMaterialCode('Oak 003', const {'materialCode': '003'}),
      'Oak 003',
    );
    expect(withMaterialCode('Oak 10', const {'materialCode': 1}), 'Oak 10 · 1');
  });

  test('a selection saved without an id is matched on its details', () {
    final saved = {'name': 'Tiles', 'materialCode': '003'};
    expect(isSameSelectionOption(saved, _tile(3)), isTrue);
    expect(isSameSelectionOption(saved, _tile(1)), isFalse);
    expect(isSameSelectionOption(null, _tile(1)), isFalse);
    expect(isSameSelectionOption(const {}, const {}), isFalse);
  });
}
