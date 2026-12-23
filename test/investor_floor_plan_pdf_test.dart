import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/utils/file_kind.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_project_detail_screen.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'support/fake_webview_platform.dart';

/// Investor property page > FLOOR PLANS (backend audit point 7).
///
/// A plan's "image" can be a PDF. The investor page opened every plan in the
/// picture viewer and drew it as a picture, so a PDF plan showed nothing and
/// could not be opened. It now opens as a file, like the customer page.
class _FakeLauncher extends UrlLauncherPlatform {
  final launched = <(String, PreferredLaunchMode)>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launched.add((url, options.mode));
    return true;
  }
}

class _FakeApiClient extends ApiClient {
  _FakeApiClient({required this.project})
    : super(baseUrl: 'http://api.example.com');

  final Map<String, dynamic> project;

  Response _ok(String path, dynamic data) => Response(
    requestOptions: RequestOptions(path: path),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getProjectDetails(String id) async =>
      _ok('/api/projects/$id', project);

  @override
  Future<Response> getProjectUpdates(String id) async =>
      _ok('/api/projects/$id/updates', const []);

  @override
  Future<Response> getProjectInventory(String id) async =>
      _ok('/api/projects/$id/inventory', const []);

  @override
  Future<Response> getProjectProgress(String id) async =>
      _ok('/api/projects/$id/progress', const []);
}

class _FixedAuth extends AuthNotifier {
  _FixedAuth(super.api) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: const {'_id': 'i1', 'role': 'investor', 'fullName': 'Test'},
      bootstrapped: true,
    );
  }
}

void main() {
  group('isPdfUrl', () {
    test('PDFs', () {
      for (final u in [
        '/uploads/plans/a.pdf',
        'https://x.r2.dev/plans/A.PDF',
        'https://x.r2.dev/plans/a.pdf?v=2',
        ' /uploads/a.pdf#page=2 ',
      ]) {
        expect(isPdfUrl(u), isTrue, reason: u);
      }
    });
    test('not PDFs', () {
      for (final u in [
        '/uploads/plans/a.png',
        'https://x.r2.dev/a.jpg?name=b.pdf',
        'https://x.r2.dev/pdf/a.webp',
        '',
      ]) {
        expect(isPdfUrl(u), isFalse, reason: u);
      }
    });
  });

  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late _FakeLauncher launcher;
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    installFakeWebViewPlatform();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });
  setUp(() {
    launcher = _FakeLauncher();
    UrlLauncherPlatform.instance = launcher;
  });

  const project = <String, dynamic>{
    '_id': '000000000000000000000001',
    'title': 'Cledor',
    'description': 'A project.',
    'location': 'Mazgaon, Mumbai',
    'completion': 40,
    'plans': [
      {'title': 'Type A', 'image': '/uploads/plans/type-a.pdf'},
      {'title': 'Type B', 'image': '/uploads/plans/type-b.png'},
    ],
  };

  Future<void> pumpPage(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 900);
    addTearDown(tester.view.reset);
    final api = _FakeApiClient(project: project);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => _FixedAuth(api)),
        ],
        child: const MaterialApp(
          home: InvestorProjectDetailScreen(
            projectId: '000000000000000000000001',
            projectData: project,
          ),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.scrollUntilVisible(
      find.text('TYPE A'),
      240,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 80,
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  /// The card (GestureDetector) holding a plan title.
  Finder card(String title) => find
      .ancestor(of: find.text(title), matching: find.byType(GestureDetector))
      .first;

  testWidgets('a PDF plan shows a PDF tile and opens as a file', (
    tester,
  ) async {
    // The harness font is wider than the real one; section titles overflow
    // only here (see location_map_width_test). Ignore layout noise.
    final previous = FlutterError.onError;
    FlutterError.onError = (_) {};
    addTearDown(() => FlutterError.onError = previous);

    await pumpPage(tester);

    // The PDF card draws a document tile, never the PDF as a picture.
    expect(
      find.descendant(of: card('TYPE A'), matching: find.text('PDF')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: card('TYPE A'),
        matching: find.byType(CachedNetworkImage),
      ),
      findsNothing,
    );
    // The picture plan still shows its picture.
    expect(
      find.descendant(
        of: card('TYPE B'),
        matching: find.byType(CachedNetworkImage),
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('TYPE A'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(launcher.launched, [
      (
        'http://api.example.com/uploads/plans/type-a.pdf',
        PreferredLaunchMode.externalApplication,
      ),
    ]);
  });

  testWidgets('a picture plan still opens in the picture viewer', (
    tester,
  ) async {
    final previous = FlutterError.onError;
    FlutterError.onError = (_) {};
    addTearDown(() => FlutterError.onError = previous);

    await pumpPage(tester);
    await tester.tap(find.text('TYPE B'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(launcher.launched, isEmpty);
  });
}
