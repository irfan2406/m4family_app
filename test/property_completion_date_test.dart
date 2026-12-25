import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_project_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_project_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/projects/guest_project_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/projects/project_detail_screen.dart';
import 'package:m4_mobile/presentation/widgets/phase_progress_rings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_webview_platform.dart';

/// Construction Progress › ESTIMATED COMPLETION DATE, as on the website
/// (mym4family.com, checked Dec 25, 2026): the admin's date when one is
/// entered; with none (SKAI sends "") the website's stand-in date, which is
/// "Q1 2028" on the investor and partner property pages and "Q1 2029" on the
/// customer and guest one. The user asked for SKAI's "Q1 2028" to stay.
class _FakeApiClient extends ApiClient {
  _FakeApiClient(this.project) : super(baseUrl: 'http://localhost');

  final Map<String, dynamic> project;

  Response _ok(String path, dynamic data) => Response(
    requestOptions: RequestOptions(path: path),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getProjectDetails(String id) async =>
      _ok('/api/catalog/projects/$id', project);

  @override
  Future<Response> getProjectUpdates(String id) async =>
      _ok('/api/projects/$id/updates', const []);

  @override
  Future<Response> getProjectInventory(String id) async =>
      _ok('/api/projects/$id/inventory', const []);

  @override
  Future<Response> getProjectProgress(String id) async =>
      _ok('/api/catalog/projects/$id/progress', [
        {
          '_id': 'p1',
          'phaseName': 'Site and Foundation',
          'phaseOrder': 1,
          'progressPercent': 0,
          'status': 'Upcoming',
          'images': const [],
          'updates': const [],
        },
      ]);

  @override
  Future<Response> getCpEmployees() async => _ok('/api/cp/employees', const []);
}

class _FixedAuth extends AuthNotifier {
  _FixedAuth(super.api) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: const {'fullName': 'Asha Rao', 'phone': '9876543210'},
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

  const id = '6a9e9bd4b157e4ba0c6fc225';
  Map<String, dynamic> project(String date) => {
    '_id': id,
    'title': 'SKAI',
    'description': 'A project.',
    'location': 'Mazgaon, Mumbai',
    'completion': 0,
    'estimatedCompletionDate': date,
  };

  /// Each portal's page, and the website's stand-in date for that page.
  final portals =
      <String, (Widget Function(Map<String, dynamic>), String fallback)>{
        'investor': (
          (p) => InvestorProjectDetailScreen(projectId: id, projectData: p),
          'Q1 2028',
        ),
        'partner': (
          (p) => CpProjectDetailScreen(projectId: id, projectData: p),
          'Q1 2028',
        ),
        'customer': (
          (p) => ProjectDetailScreen(projectId: id, projectData: p),
          'Q1 2029',
        ),
        'guest': (
          (p) => GuestProjectDetailScreen(projectId: id, projectData: p),
          'Q1 2029',
        ),
      };

  Future<void> openProgress(
    WidgetTester tester,
    Widget Function(Map<String, dynamic>) page,
    String date,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 900);
    addTearDown(tester.view.reset);
    final api = _FakeApiClient(project(date));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => _FixedAuth(api)),
        ],
        child: MaterialApp(home: page(project(date))),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    // Construction Progress: the phase rings sit just under the date.
    await tester.scrollUntilVisible(
      find.byType(PhaseProgressRings),
      240,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 80,
    );
    await tester.pump(const Duration(milliseconds: 300));
    tester.takeException();
  }

  /// The date as a page shows it: some pages break "Q1 2028" over two lines.
  bool showsDate(String date) {
    final parts = date.split(' ');
    final pattern = RegExp('^${parts[0]}\\s+${parts[1]}\$');
    return find
        .byWidgetPredicate(
          (w) => w is Text && pattern.hasMatch((w.data ?? '').trim()),
        )
        .evaluate()
        .isNotEmpty;
  }

  bool showsLabel() => find
      .byWidgetPredicate(
        (w) => w is Text && (w.data ?? '').contains('ESTIMATED'),
      )
      .evaluate()
      .isNotEmpty;

  for (final entry in portals.entries) {
    final (page, fallback) = entry.value;

    testWidgets('${entry.key}: no admin date (SKAI) → $fallback, as on the '
        'website', (tester) async {
      await openProgress(tester, page, '');
      expect(showsLabel(), isTrue);
      expect(showsDate(fallback), isTrue);
    });

    testWidgets("${entry.key}: the admin's date wins", (tester) async {
      await openProgress(tester, page, 'Q4 2027');
      expect(showsLabel(), isTrue);
      expect(showsDate('Q4 2027'), isTrue);
      expect(showsDate(fallback), isFalse);
    });
  }
}
