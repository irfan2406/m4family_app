import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/allotted_units_provider.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/custom_views_provider.dart';
import 'package:m4_mobile/presentation/screens/custom_views/my_custom_views_screen.dart';

/// Custom Views limits (backend audit point 4).
///
/// The app had 2 submissions and 30 days written into it. Now, as on the
/// website: each flat's `submissionsAllowed` (else the admin's
/// `customization_revision_limit`, else 2), the admin's
/// `customization_window_days` (else 30), and with every change used the app
/// asks POST /api/custom-views/{id}/want-change.
class _FakeApi extends ApiClient {
  _FakeApi({
    this.units = const [],
    this.history = const [],
    this.config = const {},
    this.answer = const {'status': true, 'canChange': false, 'told': false},
  }) : super(baseUrl: 'http://api.example.com');

  final List<Map<String, dynamic>> units;
  final List<Map<String, dynamic>> history;
  final Map<String, dynamic> config;
  final Map<String, dynamic> answer;
  final List<String> asked = [];

  Response _ok(Object? data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getMyUnits() async => _ok(units);

  @override
  Future<Response> getMyCustomViews() async => _ok(history);

  @override
  Future<Response> getPublicConfig() async => _ok(config);

  @override
  Future<Response> getSystemConfig() async => _ok(config);

  @override
  Future<Response> wantCustomViewChange(String customizationId) async {
    asked.add(customizationId);
    return Response(
      requestOptions: RequestOptions(path: '/'),
      statusCode: 200,
      data: answer,
    );
  }
}

Map<String, dynamic> _flat({
  int used = 2,
  Object? allowed,
  String status = 'SUBMITTED',
  DateTime? allotted,
  Object? remaining,
  Object? windowExpired,
}) => {
  'type': 'Booking',
  'bookingId': '0000000047fbb351',
  'customizationId': 'cv-1',
  'projectId': 'p1',
  'projectName': 'Clédor',
  'unitNumber': '906',
  'config': '1 BHK',
  'customizationStatus': status,
  'modificationCount': used,
  'submissionsAllowed': ?allowed,
  'remainingEdits': ?remaining,
  'windowExpired': ?windowExpired,
  if (allotted != null) 'allotmentDate': allotted.toIso8601String(),
};

const _recordId = '000000000000000000c0ffee';

/// A sent record from GET /api/custom-views/my (the History tab).
Map<String, dynamic> _record({
  int used = 2,
  Object? allowed,
  Object? remaining,
  Object? windowExpired,
}) => {
  // A real 24-character id: the History card shows its last 6.
  '_id': _recordId,
  'project': {'_id': 'p1', 'title': 'Clédor'},
  'unitNumber': '906',
  'unitType': '1 BHK',
  'bookingId': '0000000047fbb351',
  'status': 'Submitted',
  'space': 'Living Room',
  'selections': const {},
  'createdAt': '2026-12-01T10:00:00.000Z',
  'submissionsUsed': used,
  'submissionsAllowed': ?allowed,
  'remainingEdits': ?remaining,
  'windowExpired': ?windowExpired,
};

void main() {
  group('the admin limits', () {
    test('read from /api/config', () {
      final l = CustomViewsLimits.fromConfig({
        'status': true,
        'data': {
          'customization_revision_limit': 4,
          'customization_window_days': '45',
        },
      });
      expect(l.maxSubmissions, 4);
      expect(l.windowDays, 45);
    });

    test('missing, zero or nonsense: the website defaults 2 and 30', () {
      for (final data in [
        <String, dynamic>{},
        {'customization_revision_limit': 0, 'customization_window_days': -3},
        {
          'customization_revision_limit': 'x',
          'customization_window_days': null,
        },
      ]) {
        final l = CustomViewsLimits.fromConfig({'data': data});
        expect(l.maxSubmissions, 2, reason: '$data');
        expect(l.windowDays, 30, reason: '$data');
      }
      expect(CustomViewsLimits.fromConfig(null).windowDays, 30);
    });

    test("a flat's own submissionsAllowed wins", () {
      const admin = CustomViewsLimits(maxSubmissions: 2);
      expect(submissionsAllowed(_flat(allowed: 5), admin), 5);
      expect(submissionsAllowed(_flat(allowed: '3'), admin), 3);
      expect(submissionsAllowed(_flat(), admin), 2);
      expect(submissionsAllowed(_flat(allowed: 0), admin), 2);
    });
  });

  group("the website's words", () {
    test('no change left', () {
      expect(
        noChangesLeftMessage(1),
        "Your selections were already submitted and can't be changed. "
        'Please contact M4 Family if something needs to change.',
      );
      expect(
        noChangesLeftMessage(2),
        "You've already used your one change after your first submission, "
        'so your selections are final. '
        'Please contact M4 Family if something needs to change.',
      );
      expect(
        noChangesLeftMessage(3, told: true),
        "You've already used your 2 changes after your first submission, "
        "so your selections are final. We've let M4 Family know you'd like "
        'to change them.',
      );
    });

    test('window', () {
      expect(
        windowExpiredMessage(const CustomViewsLimits(windowDays: 45)),
        'The 45-day modification window for your unit specifications has '
        'expired.',
      );
    });
  });

  group('want-change answer', () {
    WantChangeAnswer read(Object? body) => WantChangeAnswer.fromResponse(
      Response(
        requestOptions: RequestOptions(path: '/'),
        data: body,
      ),
    );

    test('top level or under data', () {
      final a = read({'canChange': true, 'told': true, 'message': ' ok '});
      expect(a.canChange, isTrue);
      expect(a.told, isTrue);
      expect(a.message, 'ok');
      final b = read({
        'status': true,
        'data': {'canChange': true},
      });
      expect(b.canChange, isTrue);
      expect(b.message, isNull);
    });

    test("the server's submissionsAllowed, top level or under data", () {
      expect(
        read({'canChange': false, 'submissionsAllowed': 3}).submissionsAllowed,
        3,
      );
      expect(
        read({
          'data': {'canChange': false, 'submissionsAllowed': '4'},
        }).submissionsAllowed,
        4,
      );
      expect(read({'canChange': false}).submissionsAllowed, isNull);
      expect(read({'submissionsAllowed': 0}).submissionsAllowed, isNull);
    });

    test('the code, top level or under data', () {
      expect(
        read({'canChange': false, 'code': 'WINDOW_EXPIRED'}).code,
        WantChangeAnswer.windowExpiredCode,
      );
      expect(
        read({
          'data': {'canChange': false, 'code': ' no_changes_left '},
        }).code,
        WantChangeAnswer.noChangesLeftCode,
      );
      expect(read({'canChange': true}).code, isNull);
    });

    test('anything else is a no', () {
      expect(read('x').canChange, isFalse);
      expect(read({'canChange': 'yes'}).canChange, isFalse);
    });

    test('no record id: no request, a no', () async {
      final api = _FakeApi();
      expect((await askWantChange(api, null)).canChange, isFalse);
      expect((await askWantChange(api, '  ')).canChange, isFalse);
      expect(api.asked, isEmpty);
    });
  });

  group('opening a flat after a tap', () {
    const limits = CustomViewsLimits();

    test('changes left: opens, without asking the server', () async {
      final api = _FakeApi();
      final check = await checkAllottedUnit(
        api,
        _flat(used: 2, allowed: 3),
        limits,
      );
      expect(check.lock, isNull);
      expect(api.asked, isEmpty);
    });

    test('not sent yet: opens, without asking', () async {
      final api = _FakeApi();
      final check = await checkAllottedUnit(
        api,
        _flat(used: 9, status: 'DRAFT'),
        limits,
      );
      expect(check.lock, isNull);
      expect(api.asked, isEmpty);
    });

    test('all used, the server says yes: opens', () async {
      final api = _FakeApi(answer: const {'status': true, 'canChange': true});
      final check = await checkAllottedUnit(api, _flat(used: 2), limits);
      expect(api.asked, ['cv-1']);
      expect(check.lock, isNull);
    });

    test("all used, the server says no: the server's message", () async {
      final api = _FakeApi(
        answer: const {
          'status': false,
          'canChange': false,
          'told': true,
          'message': 'M4 Family will contact you.',
        },
      );
      final check = await checkAllottedUnit(api, _flat(used: 2), limits);
      expect(check.lock, AllottedUnitLock.revisionsUsed);
      expect(check.message, 'M4 Family will contact you.');
    });

    test('no message from the server: the website words', () async {
      final api = _FakeApi(
        answer: const {'status': true, 'canChange': false, 'told': true},
      );
      final check = await checkAllottedUnit(
        api,
        _flat(used: 3, allowed: 3),
        limits,
      );
      expect(check.message, noChangesLeftMessage(3, told: true));
    });

    test(
      'the days have passed: the server is asked, and a yes opens',
      () async {
        // An admin can now allow a change after the days (a send the server
        // still refuses shows its 403 message).
        final api = _FakeApi(answer: const {'status': true, 'canChange': true});
        final check = await checkAllottedUnit(
          api,
          _flat(used: 1, windowExpired: true),
          limits,
        );
        expect(api.asked, ['cv-1']);
        expect(check.lock, isNull);
      },
    );

    test("the days have passed and the server says no: its message", () async {
      final api = _FakeApi(
        answer: const {'canChange': false, 'message': 'The 30 days are over.'},
      );
      final check = await checkAllottedUnit(
        api,
        _flat(used: 1, windowExpired: true),
        limits,
      );
      expect(check.lock, AllottedUnitLock.windowExpired);
      expect(check.message, 'The 30 days are over.');
    });

    test('the app never counts the days itself', () async {
      // Allotted long ago, but the server sends no windowExpired: it opens.
      final api = _FakeApi();
      final flat = _flat(
        used: 1,
        allotted: DateTime.now().subtract(const Duration(days: 400)),
      );
      expect((await checkAllottedUnit(api, flat, limits)).lock, isNull);
      expect(
        (await checkAllottedUnit(
          api,
          flat,
          const CustomViewsLimits(windowDays: 1),
        )).lock,
        isNull,
      );
      expect(api.asked, isEmpty);
      expect(allottedUnitLock(flat, limits), isNull);
    });

    test("want-change's code says which limit refused", () async {
      // Changes left by the count, but the server says none are left.
      final none = await checkAllottedUnit(
        _FakeApi(answer: const {'canChange': false, 'code': 'NO_CHANGES_LEFT'}),
        _flat(used: 1, windowExpired: true),
        limits,
      );
      expect(none.lock, AllottedUnitLock.revisionsUsed);
      expect(none.message, noChangesLeftMessage(2));
      // All used by the count, but the server says it is the days.
      final days = await checkAllottedUnit(
        _FakeApi(
          answer: const {
            'canChange': false,
            'code': 'WINDOW_EXPIRED',
            'message': 'The days for changes are over.',
          },
        ),
        _flat(used: 2),
        limits,
      );
      expect(days.lock, AllottedUnitLock.windowExpired);
      expect(days.message, 'The days for changes are over.');
    });

    test("the server's remainingEdits decides, not the app's count", () async {
      // Limit 2, both used, the admin allowed one more: remainingEdits 1.
      final more = _FakeApi();
      expect(
        (await checkAllottedUnit(
          more,
          _flat(used: 2, allowed: 2, remaining: 1),
          limits,
        )).lock,
        isNull,
      );
      expect(more.asked, isEmpty);
      // After that send it is 0 again, whatever the count says.
      final none = _FakeApi();
      expect(
        (await checkAllottedUnit(
          none,
          _flat(used: 1, allowed: 3, remaining: 0),
          limits,
        )).lock,
        AllottedUnitLock.revisionsUsed,
      );
      expect(none.asked, ['cv-1']);
    });

    test(
      "the server's windowExpired decides, not the allotment date",
      () async {
        final open = _FakeApi();
        expect(
          (await checkAllottedUnit(
            open,
            _flat(
              used: 1,
              windowExpired: false,
              allotted: DateTime.now().subtract(const Duration(days: 90)),
            ),
            limits,
          )).lock,
          isNull,
        );
        expect(open.asked, isEmpty);
        final closed = _FakeApi();
        expect(
          (await checkAllottedUnit(
            closed,
            _flat(used: 1, windowExpired: true, allotted: DateTime.now()),
            limits,
          )).lock,
          AllottedUnitLock.windowExpired,
        );
        expect(closed.asked, ['cv-1']);
      },
    );

    test("the website words use the server's new total", () async {
      final api = _FakeApi(
        answer: const {'canChange': false, 'submissionsAllowed': 3},
      );
      final check = await checkAllottedUnit(api, _flat(used: 3), limits);
      expect(check.message, noChangesLeftMessage(3));
    });

    test('the automatic open never asks the server', () {
      // allottedUnitLock is what the wizard uses to open a single flat by
      // itself: it must not send want-change (that notifies M4 Family).
      expect(
        allottedUnitLock(_flat(used: 2), limits),
        AllottedUnitLock.revisionsUsed,
      );
      expect(allottedUnitLock(_flat(used: 2, allowed: 3), limits), isNull);
      // The server's own numbers here too.
      expect(allottedUnitLock(_flat(used: 2, remaining: 1), limits), isNull);
      expect(
        allottedUnitLock(_flat(used: 0, remaining: 0), limits),
        AllottedUnitLock.revisionsUsed,
      );
      expect(
        allottedUnitLock(_flat(used: 0, windowExpired: true), limits),
        AllottedUnitLock.windowExpired,
      );
    });
  });

  group('after a send', () {
    test("the website's words from remainingEdits", () {
      expect(
        remainingEditsNote({'status': true, 'remainingEdits': 1}),
        'You can change them one more time.',
      );
      expect(
        remainingEditsNote({'status': true, 'remainingEdits': 2}),
        'You can change them 2 more times.',
      );
      expect(
        remainingEditsNote({'status': true, 'remainingEdits': 0}),
        'These selections are now final.',
      );
      expect(
        remainingEditsNote({
          'status': true,
          'data': {'remainingEdits': 1},
        }),
        'You can change them one more time.',
      );
    });

    test('no remainingEdits: no extra words', () {
      expect(remainingEditsNote({'status': true}), isNull);
      expect(remainingEditsNote({'remainingEdits': 'x'}), isNull);
      expect(remainingEditsNote('ok'), isNull);
    });
  });

  group('MANAGE SELECTION', () {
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

    String? opened(WidgetTester tester) => ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    ).read(customViewsBookingIdProvider);

    Future<void> open(WidgetTester tester, _FakeApi api) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(411, 914);
      addTearDown(tester.view.reset);
      // Pushed from MY PROPERTIES, so an opened flat pushes the wizard.
      final router = GoRouter(
        initialLocation: '/my',
        routes: [
          GoRoute(path: '/', builder: (_, _) => const SizedBox()),
          GoRoute(path: '/my', builder: (_, _) => const MyCustomViewsScreen()),
          GoRoute(
            path: '/custom-views',
            builder: (_, _) => const Scaffold(body: Text('THE WIZARD')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiClientProvider.overrideWithValue(api)],
          child: MaterialApp.router(
            theme: M4Theme.lightTheme,
            routerConfig: router,
          ),
        ),
      );
      await settle(tester);
      await tester.ensureVisible(find.text('MANAGE SELECTION'));
      await settle(tester);
      tester.takeException();
    }

    testWidgets("all used: one want-change, the server's words in the popup", (
      tester,
    ) async {
      final api = _FakeApi(
        units: [_flat(used: 2)],
        answer: const {
          'canChange': false,
          'told': true,
          'message': 'We have told M4 Family.',
        },
      );
      await open(tester, api);
      await tester.tap(find.text('MANAGE SELECTION'));
      await tester.tap(find.text('MANAGE SELECTION'), warnIfMissed: false);
      await settle(tester);
      expect(api.asked, ['cv-1']);
      expect(find.text('Revision Limit Reached'), findsOneWidget);
      expect(find.text('We have told M4 Family.'), findsOneWidget);
      expect(find.text('2 of 2'), findsOneWidget);
    });

    testWidgets("a flat's own limit of 3: 2 used still opens", (tester) async {
      final api = _FakeApi(units: [_flat(used: 2, allowed: 3)]);
      await open(tester, api);
      await tester.tap(find.text('MANAGE SELECTION'));
      await settle(tester);
      expect(api.asked, isEmpty);
      expect(find.text('Revision Limit Reached'), findsNothing);
      // The flat is open in the wizard.
      expect(opened(tester), '0000000047fbb351');
    });

    testWidgets("the admin's limit of 4 from /api/config: 2 used opens", (
      tester,
    ) async {
      final api = _FakeApi(
        units: [_flat(used: 2)],
        config: const {'customization_revision_limit': 4},
      );
      await open(tester, api);
      await tester.tap(find.text('MANAGE SELECTION'));
      await settle(tester);
      expect(api.asked, isEmpty);
      expect(find.text('Revision Limit Reached'), findsNothing);
      // The flat is open in the wizard.
      expect(opened(tester), '0000000047fbb351');
    });

    testWidgets("the server's windowExpired: one want-change, its words in the "
        'popup', (tester) async {
      final api = _FakeApi(
        units: [_flat(used: 1, windowExpired: true)],
        answer: const {
          'canChange': false,
          'code': 'WINDOW_EXPIRED',
          'message': 'Please ask M4 Family to allow one more change.',
        },
      );
      await open(tester, api);
      await tester.tap(find.text('MANAGE SELECTION'));
      await settle(tester);
      expect(api.asked, ['cv-1']);
      expect(find.text('Modification Period Ended'), findsOneWidget);
      expect(
        find.text('Please ask M4 Family to allow one more change.'),
        findsOneWidget,
      );
      expect(opened(tester), isNull);
    });

    testWidgets('an admin allowed a change after the days: it opens', (
      tester,
    ) async {
      final api = _FakeApi(
        units: [_flat(used: 1, windowExpired: true)],
        answer: const {'canChange': true, 'remainingEdits': 1},
      );
      await open(tester, api);
      await tester.tap(find.text('MANAGE SELECTION'));
      await settle(tester);
      expect(api.asked, ['cv-1']);
      expect(find.text('Modification Period Ended'), findsNothing);
      expect(opened(tester), '0000000047fbb351');
    });

    /// History tab > the sent record > MODIFY SELECTIONS.
    Future<void> modify(WidgetTester tester, _FakeApi api) async {
      await open(tester, api);
      await tester.tap(find.text('HISTORY'));
      await settle(tester);
      await tester.tap(
        find
            .byWidgetPredicate(
              (w) => w.runtimeType.toString() == '_HistoryCard',
            )
            .first,
      );
      await settle(tester);
      await tester.ensureVisible(find.text('MODIFY SELECTIONS'));
      await settle(tester);
      await tester.tap(find.text('MODIFY SELECTIONS'));
      await settle(tester);
    }

    testWidgets("History: the server's remainingEdits 0 asks, its words show", (
      tester,
    ) async {
      final api = _FakeApi(
        units: [_flat(used: 1, allowed: 3)],
        history: [_record(used: 1, allowed: 3, remaining: 0)],
        answer: const {
          'canChange': false,
          'message': 'No more changes for this flat.',
        },
      );
      await modify(tester, api);
      expect(tester.takeException(), isNull);
      expect(api.asked, [_recordId]);
      expect(find.text('NO MORE CHANGES FOR THIS FLAT.'), findsOneWidget);
      expect(opened(tester), isNull);
    });

    testWidgets('History: one more change allowed (remainingEdits 1) opens', (
      tester,
    ) async {
      final api = _FakeApi(
        units: [_flat(used: 2, allowed: 3, remaining: 1)],
        history: [_record(used: 2, allowed: 3, remaining: 1)],
      );
      await modify(tester, api);
      expect(tester.takeException(), isNull);
      expect(api.asked, isEmpty);
      expect(opened(tester), '0000000047fbb351');
    });

    testWidgets("History: the server's windowExpired asks; a no shows why", (
      tester,
    ) async {
      final api = _FakeApi(
        units: [_flat(used: 1)],
        history: [_record(used: 1, windowExpired: true)],
      );
      await modify(tester, api);
      expect(tester.takeException(), isNull);
      expect(api.asked, [_recordId]);
      expect(
        find.text(
          windowExpiredMessage(const CustomViewsLimits()).toUpperCase(),
        ),
        findsOneWidget,
      );
      expect(opened(tester), isNull);
    });
  });
}
