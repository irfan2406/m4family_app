import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_project_detail_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_webview_platform.dart';

const _project = {
  '_id': 'p1',
  'title': 'Clédor',
  'description': 'A project.',
  'location': 'Mazgaon, Mumbai',
};

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://localhost');

  Response _ok(dynamic data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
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
  Future<Response> getCpEmployees() async => _ok(const []);
}

/// CP property page: the BOOKING section (call, chat, BOOK VISIT) was removed
/// on request. The Site Visit card at the top still opens the booking page.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    installFakeWebViewPlatform();
  });

  testWidgets('no Booking section; Site Visit still books', (t) async {
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = const Size(411, 914);
    addTearDown(t.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const CpProjectDetailScreen(
            projectId: 'p1',
            projectData: _project,
          ),
        ),
        GoRoute(
          path: '/cp/booking/site-visit',
          builder: (_, s) =>
              Text('visit for ${s.uri.queryParameters['projectId']}'),
        ),
      ],
    );
    await t.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_FakeApi())],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 300));
        t.takeException(); // test font widths and image cache, not this page
      }
    }

    await settle();
    Finder any(String s) => find.text(s, skipOffstage: false);
    expect(any('BOOK VISIT'), findsNothing);
    expect(any('BOOKING'), findsNothing);
    expect(any('REGISTRATION'), findsOneWidget);
    expect(any('LOCATION'), findsWidgets);

    final siteVisit = find.textContaining(
      RegExp('^site visit\$', caseSensitive: false),
      skipOffstage: false,
    );
    await t.ensureVisible(siteVisit.first);
    await settle();
    await t.tap(siteVisit.first);
    await settle();
    expect(find.text('visit for p1'), findsOneWidget);
  });
}
