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
import 'package:m4_mobile/presentation/widgets/hero_status_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_webview_platform.dart';

/// Property pages start with a photo, then cream. The phone's time and
/// battery icons stayed white after the photo scrolled away, so they could
/// hardly be seen on the cream (reported on the guest page's "‹ CLÉDOR"
/// bar). Over the photo they must be white; on cream, dark.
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
      _ok('/api/catalog/projects/$id/progress', const []);

  @override
  Future<Response> getCpEmployees() async => _ok('/api/cp/employees', const []);
}

class _FixedAuth extends AuthNotifier {
  _FixedAuth(super.api, Map<String, dynamic> user) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: user,
      bootstrapped: true,
    );
  }
}

/// The status bar style the phone would be given: the one painted under the
/// top-centre of the screen, as Flutter itself looks it up.
Brightness? _iconBrightness(WidgetTester tester) {
  final view = tester.binding.renderViews.first;
  final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
  return view.debugLayer!
      .find<SystemUiOverlayStyle>(Offset(width / 2, 2))
      ?.statusBarIconBrightness;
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

  void phone(WidgetTester tester) {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 900);
    tester.view.padding = const FakeViewPadding(top: 24);
    addTearDown(tester.view.reset);
  }

  testWidgets('HeroStatusBar: white over the photo, dark on the page', (
    tester,
  ) async {
    phone(tester);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HeroStatusBar(
            pageColor: const Color(0xFFF4EFE3),
            child: ListView(
              controller: scroll,
              padding: EdgeInsets.zero,
              children: [
                const AspectRatio(
                  aspectRatio: 16 / 9,
                  child: ColoredBox(color: Colors.black),
                ),
                for (var i = 0; i < 30; i++)
                  const SizedBox(height: 80, child: Text('row')),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_iconBrightness(tester), Brightness.light);

    // The photo is 411 * 9 / 16 = 231 tall; still behind the bar at 200.
    scroll.jumpTo(200);
    await tester.pumpAndSettle();
    expect(_iconBrightness(tester), Brightness.light);

    scroll.jumpTo(220);
    await tester.pumpAndSettle();
    expect(_iconBrightness(tester), Brightness.dark);

    // And back to white when the photo returns.
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    expect(_iconBrightness(tester), Brightness.light);
  });

  group('property pages', () {
    const id = '6a98267d991fdadba71e825d';
    const project = <String, dynamic>{
      '_id': id,
      'title': 'Clédor',
      'description': 'A project.',
      'location': 'Mazgaon, Mumbai',
      'completion': 0,
    };
    final pages = <String, Widget Function()>{
      'customer': () =>
          const ProjectDetailScreen(projectId: id, projectData: project),
      'guest': () =>
          const GuestProjectDetailScreen(projectId: id, projectData: project),
      'partner': () =>
          const CpProjectDetailScreen(projectId: id, projectData: project),
      'investor': () => const InvestorProjectDetailScreen(
        projectId: id,
        projectData: project,
      ),
    };

    for (final entry in pages.entries) {
      testWidgets('${entry.key}: dark icons once scrolled onto cream', (
        tester,
      ) async {
        phone(tester);
        // These big pages report harness-only errors (no image cache, test
        // fonts); they are not what this checks.
        final previous = FlutterError.onError;
        FlutterError.onError = (_) {};
        addTearDown(() => FlutterError.onError = previous);

        final api = _FakeApiClient(project);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              apiClientProvider.overrideWithValue(api),
              authProvider.overrideWith(
                (ref) => _FixedAuth(api, const {'fullName': 'Test User'}),
              ),
            ],
            child: MaterialApp(home: entry.value()),
          ),
        );
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 300));
        }
        expect(_iconBrightness(tester), Brightness.light, reason: 'on photo');

        // Well past the photo (and past the guest page's 180 header point).
        await tester.drag(
          find.byType(Scrollable).first,
          const Offset(0, -700),
        );
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 300));
        }
        expect(_iconBrightness(tester), Brightness.dark, reason: 'on cream');
        tester.takeException();
      });
    }
  });
}
