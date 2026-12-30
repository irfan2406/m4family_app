import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/custom_views_provider.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';
import 'package:m4_mobile/presentation/screens/custom_views/custom_views_screen.dart';
import 'package:m4_mobile/presentation/widgets/custom_views_confirm_dialog.dart';
import 'package:m4_mobile/presentation/widgets/main_shell.dart';

/// CONFIRM SELECTIONS on the customer Custom Views wizard.
///
/// POST /api/custom-views answers
///   400 {"status":false,"message":"Space and selections are required"}
/// when `space` is missing. The materials step falls back to a literal
/// 'Full Unit' when no space was chosen, so the summary reads
/// "FULL UNIT / FLOORING" while selections['space'] is still null — the save
/// then failed and the catch replaced the reason with one opaque line.
///
/// The button now asks first (YES, CONFIRM / BACK) and the popup shows the
/// save and its result. A saved flat leaves for My Custom Views: it used to
/// drop back to the Choose Materials step, which read as "not saved".
class _RecordingApi extends ApiClient {
  _RecordingApi({this.throwWith, this.body})
    : super(baseUrl: 'http://localhost');

  final Object? throwWith;
  final Map<String, dynamic>? body;
  final List<Map<String, dynamic>> calls = [];

  /// The wizard opens only for a flat in the user's own allotted list.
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

  @override
  Future<Response> submitCustomViews(Map<String, dynamic> data) async {
    calls.add(data);
    // A real round trip, so a second tap has a window to land in.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (throwWith != null) throw throwWith!;
    return Response(
      requestOptions: RequestOptions(path: '/api/custom-views'),
      statusCode: 200,
      data: body ?? {'status': true},
    );
  }
}

/// The 400 the live API returns for a missing space.
DioException get _spaceRequired => DioException(
  requestOptions: RequestOptions(path: '/api/custom-views'),
  response: Response(
    requestOptions: RequestOptions(path: '/api/custom-views'),
    statusCode: 400,
    data: {'status': false, 'message': 'Space and selections are required'},
  ),
  type: DioExceptionType.badResponse,
);

/// Options as the materials step stores them.
const _tiles = {'_id': 'o1', 'name': 'Tiles', 'materialCode': '003'};
const _paint = {'_id': 'o2', 'name': 'Wall Colors', 'materialCode': '201'};

/// The materials step (its AnimatedSwitcher key).
final _materialsStep = find.byKey(const ValueKey(1));

/// [text] inside the open popup.
Finder inPopup(String text) =>
    find.descendant(of: find.byType(Dialog), matching: find.text(text));

/// The Finalise step's own line.
final _onFinalise = find.text('Confirm your selections');

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  Future<void> settle(WidgetTester tester, [int frames = 6]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  List<Override> overrides(ApiClient api, Map<String, dynamic>? selections) => [
    apiClientProvider.overrideWithValue(api),
    projectsProvider.overrideWith(
      (ref) async => const [
        {'_id': 'p1', 'title': 'Clédor'},
      ],
    ),
    customViewsStepProvider.overrideWith((ref) => 2),
    customViewsBookingIdProvider.overrideWith((ref) => 'b1'),
    customViewsProjectProvider.overrideWith((ref) => 'p1'),
    customViewsUnitProvider.overrideWith((ref) => '1 BHK'),
    customViewsUnitNumberProvider.overrideWith((ref) => 'A-0101'),
    customViewsSelectionsProvider.overrideWith(
      (ref) =>
          selections ??
          {
            'Living Hall': {'c1': _tiles},
          },
    ),
  ];

  /// The wizard sitting on its final step (Finalise = step 2 now that Select
  /// Space is gone), with materials recorded and no `space` key — the state the
  /// save path must still derive a non-empty `space` from.
  Future<ProviderContainer> pumpAtSummary(
    WidgetTester tester,
    ApiClient api, {
    Map<String, dynamic>? selections,
    bool dark = false,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 2400);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides(api, selections),
        child: MaterialApp(
          theme: dark ? M4Theme.darkTheme : M4Theme.lightTheme,
          home: const CustomViewsScreen(),
        ),
      ),
    );
    await settle(tester, 5);
    return ProviderScope.containerOf(
      tester.element(find.byType(CustomViewsScreen)),
    );
  }

  /// CONFIRM SELECTIONS, then the popup's YES, CONFIRM once the half second
  /// in which it ignores a burst of taps is over.
  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(find.text('CONFIRM SELECTIONS'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Confirm Your Selections?'), findsOneWidget);
    await tester.tap(find.text('YES, CONFIRM'));
    await tester.pump();
  }

  testWidgets('sends a space even when none was picked', (tester) async {
    final api = _RecordingApi();
    await pumpAtSummary(tester, api);

    expect(find.text('CONFIRM SELECTIONS'), findsOneWidget);
    await confirm(tester);
    await settle(tester, 5);

    expect(api.calls, hasLength(1));
    final space = api.calls.single['space'];
    // The API rejects a null or empty space outright.
    expect(space, isNotNull);
    expect(space.toString().trim(), isNotEmpty);
    // The Select Space step was removed: with no project room setup, `space`
    // is every default room joined with ", " (what the materials tabs show).
    expect(space, 'Master Bedroom, Living Hall, Kitchen Space, Guest Suite');
  });

  testWidgets('a chosen space is sent unchanged', (tester) async {
    final api = _RecordingApi();
    await pumpAtSummary(
      tester,
      api,
      selections: {
        'spaces': ['Living Room', 'Kitchen'],
        'space': 'Living Room, Kitchen',
        'Living Room': {'c1': _tiles},
      },
    );

    await confirm(tester);
    await settle(tester, 5);

    expect(api.calls.single['space'], 'Living Room, Kitchen');
  });

  testWidgets('spaces without a joined space string still send one', (
    tester,
  ) async {
    final api = _RecordingApi();
    await pumpAtSummary(
      tester,
      api,
      selections: {
        'spaces': ['Bedroom'],
        'Bedroom': {'c1': _tiles},
      },
    );

    await confirm(tester);
    await settle(tester, 5);

    expect(api.calls.single['space'], 'Bedroom');
  });

  testWidgets('it asks first: BACK sends nothing and stays on Finalise', (
    tester,
  ) async {
    final api = _RecordingApi();
    final c = await pumpAtSummary(
      tester,
      api,
      selections: {
        'Living Room': {'c1': _tiles, 'c2': _paint},
        'Bedroom': {'c1': _tiles},
      },
    );

    await tester.tap(find.text('CONFIRM SELECTIONS'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('Confirm Your Selections?'), findsOneWidget);
    expect(
      find.text(
        'Please check your choices once more. Once confirmed, they are sent '
        'to M4 Family for approval.',
      ),
      findsOneWidget,
    );
    // The flat and how much was chosen.
    for (final text in [
      'Property',
      'Clédor',
      'Unit No.',
      'A-0101',
      'Config',
      '1 BHK',
      'Materials',
      '3 selected',
    ]) {
      expect(inPopup(text), findsOneWidget, reason: text);
    }
    // Block and wing are not set on this flat, so they are left out.
    expect(inPopup('Block / Tower'), findsNothing);
    expect(inPopup('Wing'), findsNothing);
    expect(find.text('YES, CONFIRM'), findsOneWidget);
    expect(find.text('BACK'), findsNWidgets(2)); // the popup's and the page's

    await tester.tap(find.text('BACK').last);
    await settle(tester, 3);

    expect(find.text('Confirm Your Selections?'), findsNothing);
    expect(api.calls, isEmpty);
    expect(_onFinalise, findsOneWidget);
    expect(find.text('CONFIRM SELECTIONS'), findsOneWidget);
    expect(c.read(customViewsStepProvider), 2);
  });

  testWidgets('YES saves; OK goes on to My Custom Views, never the materials', (
    tester,
  ) async {
    final api = _RecordingApi();
    final c = await pumpAtSummary(tester, api);

    await confirm(tester);
    // At once, before the 300ms round trip completes.
    expect(find.text('Saving Your Selections'), findsOneWidget);
    expect(find.text('SAVING…'), findsOneWidget);
    expect(api.calls, hasLength(1));

    await settle(tester, 5);
    expect(find.text('Saving Your Selections'), findsNothing);
    expect(find.text('CONFIRMED'), findsOneWidget);
    expect(find.text('Selections Saved'), findsOneWidget);
    expect(
      find.text('Your design profile has been securely archived and verified.'),
      findsOneWidget,
    );
    // No toast as well as the popup.
    expect(find.byType(SnackBar), findsNothing);
    // Still on Finalise underneath: the save did not move the wizard.
    expect(_materialsStep, findsNothing);
    expect(c.read(customViewsBookingIdProvider), 'b1');

    await tester.tap(find.text('OK'));
    await settle(tester, 3);

    expect(find.text('Selections Saved'), findsNothing);
    expect(c.read(navigationProvider), 7, reason: 'My Custom Views tab');
    // The flat is closed: the next visit opens it afresh, with the server's
    // checks, instead of resuming the finished wizard.
    expect(c.read(customViewsBookingIdProvider), isNull);
    expect(_materialsStep, findsNothing);
    expect(api.calls, hasLength(1));
  });

  testWidgets('the saved popup carries the server\'s word on changes left', (
    tester,
  ) async {
    final api = _RecordingApi(body: {'status': true, 'remainingEdits': 2});
    await pumpAtSummary(tester, api);
    await confirm(tester);
    await settle(tester, 3);
    expect(find.text('You can change them 2 more times.'), findsOneWidget);
  });

  testWidgets('no change left after this one: says the choices are final', (
    tester,
  ) async {
    final api = _RecordingApi(body: {'status': true, 'remainingEdits': 0});
    await pumpAtSummary(tester, api);
    await confirm(tester);
    await settle(tester, 3);
    expect(find.text('These selections are now final.'), findsOneWidget);
  });

  testWidgets('while saving the popup cannot be closed', (tester) async {
    final api = _RecordingApi();
    final c = await pumpAtSummary(tester, api);

    await confirm(tester);
    // BACK, still fading out, and a tap outside the popup.
    await tester.tap(find.text('BACK').last, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 20));
    await tester.tapAt(const Offset(4, 4));
    await tester.pump(const Duration(milliseconds: 20));
    // The phone's Back button.
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Saving Your Selections'), findsOneWidget);

    await settle(tester, 3);
    expect(find.text('Selections Saved'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await settle(tester, 3);
    expect(c.read(navigationProvider), 7);
  });

  testWidgets('a saved popup closed by a tap outside still moves on', (
    tester,
  ) async {
    final api = _RecordingApi();
    final c = await pumpAtSummary(tester, api);
    await confirm(tester);
    await settle(tester, 3);
    expect(find.text('Selections Saved'), findsOneWidget);

    await tester.tapAt(const Offset(4, 4));
    await settle(tester, 3);
    expect(find.text('Selections Saved'), findsNothing);
    expect(c.read(navigationProvider), 7);
    expect(c.read(customViewsBookingIdProvider), isNull);
  });

  testWidgets('repeat taps open one popup and fire one request', (
    tester,
  ) async {
    final api = _RecordingApi();
    await pumpAtSummary(tester, api);

    // Hammer the button: one popup, and the burst does not close it.
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('CONFIRM SELECTIONS'), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Confirm Your Selections?'), findsOneWidget);

    // ...then the popup's own button.
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('YES, CONFIRM'), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 20));
    }
    await settle(tester, 4);

    expect(api.calls, hasLength(1));
    expect(find.text('Selections Saved'), findsOneWidget);
  });

  testWidgets('a failure shows what the server said', (tester) async {
    final api = _RecordingApi(throwWith: _spaceRequired);
    final c = await pumpAtSummary(tester, api);

    await confirm(tester);
    await settle(tester, 3);

    expect(find.text('Selections Not Saved'), findsOneWidget);
    expect(find.text('Space and selections are required'), findsOneWidget);
    expect(find.text('CONFIRMED'), findsNothing);

    await tester.tap(find.text('OK'));
    await settle(tester, 3);
    // ...and the user is back on Finalise with a usable button, the flat
    // still open, rather than stuck on SAVING or sent elsewhere.
    expect(find.text('Selections Not Saved'), findsNothing);
    expect(find.text('CONFIRM SELECTIONS'), findsOneWidget);
    expect(_onFinalise, findsOneWidget);
    expect(c.read(navigationProvider), 0);
    expect(c.read(customViewsBookingIdProvider), 'b1');
  });

  testWidgets('a 200 that reports failure is no longer silent', (tester) async {
    final api = _RecordingApi(
      body: {'status': false, 'message': 'Unit already customised'},
    );
    final c = await pumpAtSummary(tester, api);

    await confirm(tester);
    await settle(tester, 3);

    expect(find.text('Selections Not Saved'), findsOneWidget);
    expect(find.text('Unit already customised'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await settle(tester, 3);
    expect(c.read(navigationProvider), 0);
  });

  testWidgets('nothing chosen: says so, sends nothing, opens the materials', (
    tester,
  ) async {
    final api = _RecordingApi();
    final c = await pumpAtSummary(tester, api, selections: {});

    await tester.tap(find.text('CONFIRM SELECTIONS'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('No Materials Selected'), findsOneWidget);
    expect(
      find.text('Please select at least one material option first.'),
      findsOneWidget,
    );
    expect(find.text('Confirm Your Selections?'), findsNothing);

    await tester.tap(find.text('OK'));
    await settle(tester, 3);
    expect(find.text('No Materials Selected'), findsNothing);
    expect(api.calls, isEmpty);
    expect(c.read(customViewsStepProvider), kFirstCustomViewsStep);
    expect(_materialsStep, findsOneWidget);
  });

  testWidgets('opened as its own page: OK goes back to the page below', (
    tester,
  ) async {
    final api = _RecordingApi();
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 2400);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides(api, null),
        child: MaterialApp(
          theme: M4Theme.lightTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const CustomViewsScreen(),
                    ),
                  ),
                  child: const Text('MY CUSTOM VIEWS PAGE'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('MY CUSTOM VIEWS PAGE'));
    await settle(tester, 5);
    final c = ProviderScope.containerOf(
      tester.element(find.byType(CustomViewsScreen)),
    );

    await confirm(tester);
    await settle(tester, 3);
    await tester.tap(find.text('OK'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    // While the page slides away it still shows Finalise: the flat is closed
    // only once it has gone, so no other step flashes up.
    expect(c.read(customViewsBookingIdProvider), 'b1');
    expect(_materialsStep, findsNothing);

    await settle(tester, 4);
    expect(find.byType(CustomViewsScreen), findsNothing);
    expect(find.text('MY CUSTOM VIEWS PAGE'), findsOneWidget);
    expect(c.read(customViewsBookingIdProvider), isNull);
    // A page of its own does not switch the shell's tabs.
    expect(c.read(navigationProvider), 0);
  });

  testWidgets(
    'iOS: the native alerts ask, then say it was saved',
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    (tester) async {
      final api = _RecordingApi(body: {'status': true, 'remainingEdits': 1});
      final c = await pumpAtSummary(tester, api);

      await tester.tap(find.text('CONFIRM SELECTIONS'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(CupertinoAlertDialog), findsOneWidget);
      expect(find.text('Confirm Your Selections?'), findsOneWidget);
      expect(find.textContaining('Unit No.: A-0101'), findsOneWidget);
      expect(find.textContaining('Materials: 1 selected'), findsOneWidget);

      await tester.tap(find.text('Confirm'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      // Between the two alerts the page's own button shows the save.
      expect(find.text('SAVING…'), findsOneWidget);

      await settle(tester, 5);
      expect(find.byType(CupertinoAlertDialog), findsOneWidget);
      expect(find.text('Selections Saved'), findsOneWidget);
      expect(
        find.textContaining('You can change them one more time.'),
        findsOneWidget,
      );

      await tester.tap(find.text('OK'));
      await settle(tester, 5);
      expect(find.byType(CupertinoAlertDialog), findsNothing);
      expect(api.calls, hasLength(1));
      expect(c.read(navigationProvider), 7);
      expect(debugDefaultTargetPlatformOverride, TargetPlatform.iOS);
    },
  );

  testWidgets(
    'iOS: Back sends nothing',
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    (tester) async {
      final api = _RecordingApi();
      await pumpAtSummary(tester, api);

      await tester.tap(find.text('CONFIRM SELECTIONS'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text('Back'));
      await settle(tester, 5);

      expect(find.byType(CupertinoAlertDialog), findsNothing);
      expect(api.calls, isEmpty);
      expect(find.text('CONFIRM SELECTIONS'), findsOneWidget);
    },
  );

  for (final dark in [false, true]) {
    testWidgets('the popup takes the app\'s ${dark ? 'dark' : 'light'} card', (
      tester,
    ) async {
      final api = _RecordingApi();
      await pumpAtSummary(tester, api, dark: dark);
      await tester.tap(find.text('CONFIRM SELECTIONS'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      final dialog = tester.widget<Dialog>(find.byType(Dialog));
      expect(
        dialog.backgroundColor,
        dark ? const Color(0xFF141B3A) : const Color(0xFFF4EFE3),
      );
      // Everything fits: no overflow on a 411dp phone.
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('BACK').last);
      await settle(tester, 2);
    });
  }

  testWidgets('fits a 320dp phone', (tester) async {
    final api = _RecordingApi();
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(320, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides(api, {
          'Living Room': {'c1': _tiles, 'c2': _paint},
        }),
        child: MaterialApp(
          theme: M4Theme.lightTheme,
          home: const CustomViewsScreen(),
        ),
      ),
    );
    await settle(tester, 5);
    await confirm(tester);
    expect(tester.takeException(), isNull);
    await settle(tester, 3);
    expect(find.text('Selections Saved'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a short 320dp screen scrolls the popup instead of cutting it', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(320, 480);
    addTearDown(tester.view.reset);
    var saved = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: M4Theme.lightTheme,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => saved = await confirmAndSaveSelections(
                  context,
                  details: const [
                    ('Property', 'Clédor'),
                    ('Unit No.', '1201'),
                    ('Config', '1 BHK'),
                    ('Block / Tower', 'A'),
                    ('Wing', 'East'),
                    ('Materials', '6 selected'),
                  ],
                  save: () async => const CustomViewsSaveResult.saved(
                    note: 'You can change them 2 more times.',
                  ),
                ),
                child: const Text('OPEN'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('OPEN'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    // The buttons are reached by scrolling the popup.
    await tester.scrollUntilVisible(
      find.text('YES, CONFIRM'),
      100,
      scrollable: find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(find.text('YES, CONFIRM'));
    await settle(tester, 3);
    expect(find.text('Selections Saved'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.text('OK'),
      100,
      scrollable: find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(find.text('OK'));
    await settle(tester, 2);
    expect(saved, isTrue);
  });

  testWidgets('a save that throws still ends in a closable popup', (
    tester,
  ) async {
    var saved = true;
    await tester.pumpWidget(
      MaterialApp(
        theme: M4Theme.lightTheme,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => saved = await confirmAndSaveSelections(
                  context,
                  details: const [('Materials', '1 selected')],
                  save: () async => throw StateError('boom'),
                ),
                child: const Text('OPEN'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('OPEN'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('YES, CONFIRM'));
    await settle(tester, 2);
    expect(find.text('Selections Not Saved'), findsOneWidget);
    expect(find.text('Failed to save selections.'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await settle(tester, 2);
    expect(find.byType(Dialog), findsNothing);
    expect(saved, isFalse);
  });
}
