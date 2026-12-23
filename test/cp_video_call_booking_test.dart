import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_project_detail_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_webview_platform.dart';

/// Partner property page › Video Call (Connect Now). The server no longer
/// lets a partner change a lead's date (PATCH /api/leads → 403 "Only an admin
/// can change a lead's date"), so the booking for a client just registered
/// failed, and any other client got only a lead with no visit card. It is now
/// booked like the Book Visit screen: POST /api/cp/visits, which also makes
/// the partner's lead.
const _id = '6a98267d991fdadba71e825d';
const _ravi = '64b0c0ffee00000000000e01';
const _project = <String, dynamic>{
  '_id': _id,
  'title': 'Clédor',
  'description': 'A project.',
  'location': 'Mazgaon, Mumbai',
  'completion': 0,
};

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://localhost');

  final visits = <Map<String, dynamic>>[];
  final leads = <Map<String, dynamic>>[];
  final leadEdits = <String>[];

  Response _ok(dynamic data, [int code = 200]) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: code,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getProjectDetails(String id) async => _ok(_project);
  @override
  Future<Response> getProjectUpdates(String id) async => _ok(const []);
  @override
  Future<Response> getProjectInventory(String id) async => _ok(const []);
  @override
  Future<Response> getProjectProgress(String id) async => _ok(const []);
  @override
  Future<Response> getCpEmployees() async => _ok(const [
    {'_id': _ravi, 'name': 'Ravi'},
  ]);
  @override
  Future<Response> getFavorites() async => _ok(const []);

  @override
  Future<Response> createCpVisit(Map<String, dynamic> data) async {
    visits.add(data);
    return _ok(const {}, 201);
  }

  @override
  Future<Response> submitLead(Map<String, dynamic> data) async {
    leads.add(data);
    return _ok(const {'_id': '64b0c0ffee0000000000aaaa'}, 201);
  }

  /// What the server answers a partner now.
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
  _FixedAuth(super.api) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: const {'_id': '64b0c0ffee0000000000c0c0', 'role': 'cp'},
      bootstrapped: true,
    );
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    installFakeWebViewPlatform();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> settle(WidgetTester t, [int frames = 6]) async {
    for (var i = 0; i < frames; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
  }

  Future<_FakeApi> pump(WidgetTester t) async {
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = const Size(411, 1400);
    addTearDown(t.view.reset);
    final previous = FlutterError.onError;
    FlutterError.onError = (_) {}; // harness-only image / font errors
    addTearDown(() => FlutterError.onError = previous);
    final api = _FakeApi();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => _FixedAuth(api)),
          projectsProvider.overrideWith((ref) async => const [_project]),
        ],
        child: const MaterialApp(
          home: CpProjectDetailScreen(projectId: _id, projectData: _project),
        ),
      ),
    );
    await settle(t);
    return api;
  }

  /// The last match: the Video Call panel is built after the page's
  /// registration form, which uses the same hints.
  Future<void> tapLast(WidgetTester t, Finder f) async {
    await t.ensureVisible(f.last);
    await t.pump();
    await t.tap(f.last, warnIfMissed: false);
    await settle(t, 3);
  }

  Future<void> type(WidgetTester t, String hint, String value) async {
    final field = find.ancestor(
      of: find.text(hint),
      matching: find.byType(TextField),
    );
    await t.ensureVisible(field.last);
    await t.enterText(field.last, value);
    await t.pump();
  }

  Future<void> fillPanel(WidgetTester t, {required bool other}) async {
    await tapLast(t, find.text('Connect Now'));
    await tapLast(t, find.text('— Select —'));
    await tapLast(t, find.text(other ? '+ OTHER (TYPE NAME)' : 'RAVI'));
    if (other) await type(t, 'Enter Employee Name', 'Sunil');
    await type(t, 'Enter Client Name', 'Asha Mehta');
    await type(t, 'Enter Mobile Number', '+91 98765 43210');
    await type(t, 'Enter Email Address', 'asha@example.com');
    await tapLast(t, find.text('Select date & time'));
    await tapLast(t, find.text('CONFIRM'));
  }

  testWidgets('a picked team member: POST /api/cp/visits, no lead edit', (
    t,
  ) async {
    final api = await pump(t);
    await fillPanel(t, other: false);
    await tapLast(t, find.text('SUBMIT'));

    expect(api.leadEdits, isEmpty);
    expect(api.leads, isEmpty);
    expect(api.visits, hasLength(1));
    final sent = api.visits.single;
    expect(sent['projectId'], _id);
    expect(sent['employeeId'], _ravi);
    expect(sent.containsKey('employeeName'), isFalse);
    expect(sent['clientName'], 'Asha Mehta');
    // Digits only, as the server asks.
    expect(sent['clientPhone'], '9876543210');
    expect(sent['clientEmail'], 'asha@example.com');
    expect(sent['visitType'], 'Video Call');
    expect(sent['visitDate'], isA<String>());
    expect(sent['visitTime'], matches(RegExp(r'^\d{1,2}:\d{2} (AM|PM)$')));
    expect(find.text('Request submitted'), findsOneWidget);
    await settle(t, 12);
  });

  testWidgets('"+ Other": the typed name, never the literal "other"', (
    t,
  ) async {
    final api = await pump(t);
    await fillPanel(t, other: true);
    await tapLast(t, find.text('SUBMIT'));

    expect(api.visits, hasLength(1));
    final sent = api.visits.single;
    expect(sent['employeeName'], 'Sunil');
    expect(sent.containsKey('employeeId'), isFalse);
    expect(sent.values, isNot(contains('other')));
    await settle(t, 12);
  });

  testWidgets('"+ Other" with no name typed is stopped here', (t) async {
    final api = await pump(t);
    await tapLast(t, find.text('Connect Now'));
    await tapLast(t, find.text('— Select —'));
    await tapLast(t, find.text('+ OTHER (TYPE NAME)'));
    await tapLast(t, find.text('SUBMIT'));
    expect(api.visits, isEmpty);
    expect(find.text('Enter or select employee name'), findsOneWidget);
    await settle(t, 12);
  });
}
