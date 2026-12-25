import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/utils/schedule_visit_route.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_site_visit_screen.dart';
import 'package:m4_mobile/presentation/screens/support/schedule_visit_screen.dart';
import 'package:m4_mobile/presentation/screens/support/support_screen.dart';

/// Support Hub › Schedule Visit sits in all three signed-in portals.
///
/// Partner: it opens the partner's Book Visit form, as the website's
/// `/cp/support` page does (`/cp/booking/schedule-visit`), so the visit is
/// saved with `POST /api/cp/visits` under the partner. It used to open the
/// customer form, which saved a lead with source "online" and no partner.
///
/// Customer / investor: the Schedule Visit form, sending exactly what it sent
/// before, plus the VISIT TYPE picked on it (Site Visit, the default, or
/// Video Call).
const _projectId = '64b0c0ffee0000000000abcd';
const _project = {
  '_id': _projectId,
  'title': 'Aura Heights',
  'location': {'name': 'Grant Road'},
};

class _FakeApiClient extends ApiClient {
  _FakeApiClient() : super(baseUrl: 'http://localhost');

  final visits = <Map<String, dynamic>>[];
  final leads = <Map<String, dynamic>>[];

  Response _ok(String path, [int code = 200]) => Response(
    requestOptions: RequestOptions(path: path),
    statusCode: code,
    data: {'status': true},
  );

  @override
  Future<Response> getCpEmployees() async => Response(
    requestOptions: RequestOptions(path: '/api/cp/employees'),
    statusCode: 200,
    data: {
      'status': true,
      'data': [
        {'_id': 'e1', 'name': 'Ravi'},
      ],
    },
  );

  @override
  Future<Response> createCpVisit(Map<String, dynamic> data) async {
    visits.add(data);
    return _ok('/api/cp/visits', 201);
  }

  @override
  Future<Response> submitLead(Map<String, dynamic> data) async {
    leads.add(data);
    return _ok('/api/leads');
  }

  /// What the server answers a partner who changes a lead's date now.
  final leadEdits = <String>[];
  @override
  Future<Response> updateLead(String id, Map<String, dynamic> data) async {
    leadEdits.add(id);
    final options = RequestOptions(path: '/api/leads/$id');
    throw DioException(
      requestOptions: options,
      type: DioExceptionType.badResponse,
      response: Response(
        requestOptions: options,
        statusCode: 403,
        data: {
          'status': false,
          'message': "Only an admin can change a lead's date.",
        },
      ),
    );
  }
}

class _FixedAuth extends AuthNotifier {
  _FixedAuth(ApiClient api, Map<String, dynamic> user) : super(api) {
    state = AuthState(user: user, bootstrapped: true);
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    // AuthNotifier reads the stored token on construction; without a handler
    // that throws MissingPluginException before the screen ever builds.
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  Future<void> settle(WidgetTester t, [int frames = 5]) async {
    for (var i = 0; i < frames; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
  }

  List<Override> overridesFor(_FakeApiClient api, String role) => [
    apiClientProvider.overrideWithValue(api),
    authProvider.overrideWith(
      (ref) => _FixedAuth(api, {
        'role': role,
        'fullName': 'Deepak',
        'phone': '9721591890',
      }),
    ),
    projectsProvider.overrideWith((ref) async => const <dynamic>[_project]),
  ];

  /// The app's own routes for this flow: the Support tab, the partner's Book
  /// Visit form and the old `/support/schedule-visit` address.
  Future<_FakeApiClient> pumpRouter(
    WidgetTester t, {
    required String role,
    String location = '/support',
  }) async {
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = const Size(411, 914);
    addTearDown(t.view.reset);
    final api = _FakeApiClient();
    final router = GoRouter(
      initialLocation: location,
      routes: [
        GoRoute(path: '/support', builder: (_, _) => const SupportScreen()),
        GoRoute(
          path: cpScheduleVisitPath,
          builder: (_, _) => const CpSiteVisitScreen(),
        ),
        GoRoute(
          path: '/support/schedule-visit',
          redirect: scheduleVisitRedirect,
          builder: (_, _) => const ScheduleVisitScreen(),
        ),
      ],
    );
    await t.pumpWidget(
      ProviderScope(
        overrides: overridesFor(api, role),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await settle(t);
    return api;
  }

  Future<void> tapText(WidgetTester t, String text) async {
    final f = find.text(text).last;
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await settle(t, 3);
  }

  Future<void> type(WidgetTester t, String hint, String value) async {
    final field = find.ancestor(
      of: find.text(hint),
      matching: find.byType(TextField),
    );
    await t.ensureVisible(field);
    await t.enterText(field, value);
    await t.pump();
  }

  group('partner: Support › Schedule Visit is the Book Visit form', () {
    testWidgets('the tile opens the Book Visit form, not the customer one', (
      t,
    ) async {
      await pumpRouter(t, role: 'cp');
      await tapText(t, 'Schedule Visit');
      expect(t.takeException(), isNull);
      expect(find.byType(CpSiteVisitScreen), findsOneWidget);
      expect(find.byType(ScheduleVisitScreen), findsNothing);
      // The client's own details, typed by the partner, not their account's.
      expect(find.text('Enter Full Name'), findsOneWidget);
      expect(find.text('Deepak'), findsNothing);
    });

    testWidgets('the visit is sent to POST /api/cp/visits, never /api/leads', (
      t,
    ) async {
      final api = await pumpRouter(t, role: 'cp');
      await tapText(t, 'Schedule Visit');

      await type(t, 'Enter Full Name', 'Asha Mehta');
      await type(t, 'Enter Mobile Number', '9876543210');
      await tapText(t, 'CHOOSE PROPERTY');
      await tapText(t, 'AURA HEIGHTS');
      await tapText(t, 'SELECT EMPLOYEE');
      await tapText(t, 'RAVI');
      await tapText(t, 'SELECT DATE & TIME');
      await tapText(t, 'CONFIRM');
      await tapText(t, 'SECURE BOOKING');
      expect(t.takeException(), isNull);

      expect(api.leads, isEmpty);
      expect(api.visits, hasLength(1));
      final sent = api.visits.single;
      expect(sent['projectId'], _projectId);
      expect(sent['employeeId'], 'e1');
      expect(sent['clientName'], 'Asha Mehta');
      expect(sent['clientPhone'], '9876543210');
      expect(sent['visitType'], 'Site Visit');
      expect(sent['visitDate'], isA<String>());
      expect(sent['visitTime'], isA<String>());
      // Back on the Support page once the visit is saved.
      expect(find.byType(CpSiteVisitScreen), findsNothing);
      expect(find.text('SUPPORT HUB'), findsOneWidget);
      await settle(t, 15); // let the confirmation message time out
    });

    testWidgets('opened with a registration lead id: the visit only, no lead '
        'edit and no "lead update failed"', (t) async {
      // The partner property page used to open Book Visit with ?leadId=, and
      // the form then changed that lead's date, which the server now refuses.
      // POST /api/cp/visits makes the partner's lead itself.
      final api = await pumpRouter(t, role: 'cp');
      GoRouter.of(
        t.element(find.byType(SupportScreen)),
      ).push('$cpScheduleVisitPath?leadId=64b0c0ffee0000000000aaaa');
      await settle(t);
      expect(find.byType(CpSiteVisitScreen), findsOneWidget);

      await type(t, 'Enter Full Name', 'Asha Mehta');
      await type(t, 'Enter Mobile Number', '9876543210');
      await tapText(t, 'CHOOSE PROPERTY');
      await tapText(t, 'AURA HEIGHTS');
      await tapText(t, 'SELECT EMPLOYEE');
      await tapText(t, 'RAVI');
      await tapText(t, 'SELECT DATE & TIME');
      await tapText(t, 'CONFIRM');
      await tapText(t, 'SECURE BOOKING');
      expect(t.takeException(), isNull);

      // No lead edit, so no "Visit scheduled, but the lead update failed".
      expect(api.leadEdits, isEmpty);
      expect(api.visits, hasLength(1));
      expect(api.visits.single['clientName'], 'Asha Mehta');
      expect(find.byType(CpSiteVisitScreen), findsNothing);
      await settle(t, 15);
    });

    testWidgets('the old /support/schedule-visit address goes there too', (
      t,
    ) async {
      await pumpRouter(t, role: 'cp', location: '/support/schedule-visit');
      expect(t.takeException(), isNull);
      expect(find.byType(CpSiteVisitScreen), findsOneWidget);
      expect(find.byType(ScheduleVisitScreen), findsNothing);
    });
  });

  group('customer and investor are untouched', () {
    for (final role in <String>['user', 'investor']) {
      testWidgets('$role: the tile still opens the Schedule Visit form', (
        t,
      ) async {
        await pumpRouter(t, role: role);
        await tapText(t, 'Schedule Visit');
        expect(t.takeException(), isNull);
        expect(find.byType(ScheduleVisitScreen), findsOneWidget);
        expect(find.byType(CpSiteVisitScreen), findsNothing);
      });

      testWidgets('$role: /support/schedule-visit stays on that form', (
        t,
      ) async {
        await pumpRouter(t, role: role, location: '/support/schedule-visit');
        expect(find.byType(ScheduleVisitScreen), findsOneWidget);
        expect(find.byType(CpSiteVisitScreen), findsNothing);
      });

      testWidgets('$role: the request is the same as before, with the visit '
          'date and time', (t) async {
        final api = await pumpRouter(t, role: role);
        await tapText(t, 'Schedule Visit');
        await tapText(t, 'CHOOSE PROPERTY');
        await tapText(t, 'AURA HEIGHTS - GRANT ROAD');
        await tapText(t, 'SELECT DATE & TIME');
        await tapText(t, 'CONFIRM');
        await tapText(t, 'SECURE BOOKING');
        expect(t.takeException(), isNull);

        expect(api.visits, isEmpty);
        final sent = api.leads.single;
        expect(sent.keys.toSet(), {
          'name',
          'phone',
          'interest',
          'projectId',
          'message',
          'visitDate',
          'visitTime',
          'source',
        });
        expect(sent['name'], 'Deepak');
        expect(sent['phone'], '9721591890');
        expect(sent['interest'], 'Site Visit');
        expect(sent['projectId'], _projectId);
        expect(sent['source'], 'online');
        // POST /api/leads: visitDate YYYY-MM-DD, visitTime "11:00 AM" (India).
        expect(sent['visitDate'], matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
        expect(sent['visitTime'], matches(RegExp(r'^\d{1,2}:\d{2} (AM|PM)$')));
        expect(
          sent['message'],
          matches(
            RegExp(
              r'^Visit type: Site Visit\. '
              r'Date: \d{4}-\d{2}-\d{2}, Time: \d{2}:\d{2} (AM|PM)\. '
              r'Notes: $',
            ),
          ),
        );
        await settle(t, 15); // let the confirmation message time out
      });

      testWidgets('$role: VISIT TYPE Video Call is sent as a Video Call', (
        t,
      ) async {
        final api = await pumpRouter(t, role: role);
        await tapText(t, 'Schedule Visit');
        // Both choices, Site Visit picked to start with (as before).
        expect(find.text('VISIT TYPE'), findsOneWidget);
        expect(find.text('SITE VISIT'), findsOneWidget);
        expect(find.text('VIDEO CALL'), findsOneWidget);
        expect(find.textContaining('PICK-UP AND DROP'), findsOneWidget);

        await tapText(t, 'VIDEO CALL');
        // Pick-up and drop is only for visiting the site.
        expect(find.textContaining('PICK-UP AND DROP'), findsNothing);
        await tapText(t, 'CHOOSE PROPERTY');
        await tapText(t, 'AURA HEIGHTS - GRANT ROAD');
        await tapText(t, 'SELECT DATE & TIME');
        await tapText(t, 'CONFIRM');
        await tapText(t, 'SECURE BOOKING');
        expect(t.takeException(), isNull);

        expect(api.visits, isEmpty);
        final sent = api.leads.single;
        expect(sent['interest'], 'Video Call');
        expect(sent['source'], 'online');
        expect(sent['projectId'], _projectId);
        expect(sent['visitDate'], matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
        expect(sent['visitTime'], matches(RegExp(r'^\d{1,2}:\d{2} (AM|PM)$')));
        expect(sent['message'], startsWith('Visit type: Video Call. Date: '));
        await settle(t, 15);
      });

      testWidgets('$role: switching back to Site Visit sends a Site Visit', (
        t,
      ) async {
        final api = await pumpRouter(t, role: role);
        await tapText(t, 'Schedule Visit');
        await tapText(t, 'VIDEO CALL');
        await tapText(t, 'SITE VISIT');
        expect(find.textContaining('PICK-UP AND DROP'), findsOneWidget);
        await tapText(t, 'CHOOSE PROPERTY');
        await tapText(t, 'AURA HEIGHTS - GRANT ROAD');
        await tapText(t, 'SELECT DATE & TIME');
        await tapText(t, 'CONFIRM');
        await tapText(t, 'SECURE BOOKING');
        expect(t.takeException(), isNull);
        expect(api.leads.single['interest'], 'Site Visit');
        await settle(t, 15);
      });
    }
  });

  group('the Schedule Visit form itself', () {
    Future<void> pumpForm(
      WidgetTester tester, {
      required String role,
      double dp = 411,
      double textScale = 1.0,
    }) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = Size(dp, 1400);
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: overridesFor(_FakeApiClient(), role),
          child: const MaterialApp(home: ScheduleVisitScreen()),
        ),
      );
      await settle(tester, 4);
    }

    for (final role in <String>['user', 'investor']) {
      testWidgets('$role keeps the short form', (tester) async {
        // The tight case too: a small screen at a large system font.
        await pumpForm(tester, role: role, dp: 360, textScale: 1.5);
        expect(tester.takeException(), isNull);

        expect(find.text('SCHEDULE VISIT'), findsOneWidget);
        // Header kicker removed app-wide.
        expect(find.text('PREMIUM PROTOCOL'), findsNothing);
        expect(find.text('SELECT PROPERTY'), findsOneWidget);
        expect(find.text('CHOOSE PROPERTY'), findsOneWidget);
        expect(find.text('FULL NAME'), findsNothing);
        expect(find.text('PHONE NUMBER'), findsNothing);
        expect(find.text('HANDLED BY (EMPLOYEE)'), findsNothing);
        // The one choice it does have: VISIT TYPE (asked for Dec 24, 2026).
        expect(find.text('VISIT TYPE'), findsOneWidget);
        expect(find.text('SITE VISIT'), findsOneWidget);
        expect(find.text('VIDEO CALL'), findsOneWidget);
      });
    }

    testWidgets('the partner-only fields are gone from it', (tester) async {
      await pumpForm(tester, role: 'cp');
      expect(tester.takeException(), isNull);
      expect(find.text('SCHEDULE VISIT'), findsOneWidget);
      expect(find.text('FULL NAME'), findsNothing);
      expect(find.text('HANDLED BY (EMPLOYEE)'), findsNothing);
      expect(find.text('SELECT EMPLOYEE'), findsNothing);
    });

    for (final dp in <double>[320, 360, 411]) {
      for (final scale in <double>[1.0, 1.3, 1.5]) {
        testWidgets('${dp.toInt()}dp @ ${scale}x lays out without overflow', (
          tester,
        ) async {
          await pumpForm(tester, role: 'user', dp: dp, textScale: scale);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('isPartnerAccount', () {
    test('reads the role from the account, any case', () {
      expect(isPartnerAccount(AuthState(user: {'role': 'cp'})), isTrue);
      expect(isPartnerAccount(AuthState(user: {'role': 'CP'})), isTrue);
      expect(isPartnerAccount(AuthState(role: 'cp')), isTrue);
    });

    test('customers, investors and signed-out users are not partners', () {
      expect(isPartnerAccount(AuthState(user: {'role': 'user'})), isFalse);
      expect(isPartnerAccount(AuthState(user: {'role': 'investor'})), isFalse);
      expect(isPartnerAccount(AuthState()), isFalse);
    });
  });
}
