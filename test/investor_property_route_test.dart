import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/utils/investor_project_route.dart';
import 'package:m4_mobile/data/models/project_filters.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';
import 'package:m4_mobile/presentation/screens/projects/project_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/projects/project_list_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_webview_platform.dart';

/// An investor sees ONE property page: the investor page (the one investor
/// Home opens) also from the Properties tab, Explore Properties and the
/// community pages. Those opened the customer page instead, with different
/// sections and a different made-up finish date (found Dec 24, 2026).
class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://localhost');

  Response _ok(dynamic data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getProjectDetails(String id) async => _ok(_skai);

  @override
  Future<Response> getProjectUpdates(String id) async => _ok(const []);

  @override
  Future<Response> getProjectInventory(String id) async => _ok(const []);

  @override
  Future<Response> getProjectProgress(String id) async => _ok(const []);
}

class _FixedAuth extends AuthNotifier {
  _FixedAuth(super.api, String role) {
    state = AuthState(
      status: AuthStatus.authenticated,
      role: role,
      user: {'fullName': 'Asha Rao', 'role': role},
      bootstrapped: true,
    );
  }
}

const _id = '6a9e9bd4b157e4ba0c6fc225';
const _skai = {
  '_id': _id,
  'title': 'SKAI',
  'status': 'Ongoing',
  'location': {'name': 'Mazgaon'},
  'createdAt': '2025-08-29T10:00:00.000Z',
};

final _filters = ProjectFilters.fromJson({
  'status': true,
  'data': {'groups': const [], 'projects': const {}},
});

void main() {
  group('isInvestorAccount', () {
    test('the role on the user or on the session', () {
      expect(
        isInvestorAccount(AuthState(user: const {'role': 'investor'})),
        isTrue,
      );
      expect(isInvestorAccount(AuthState(role: 'INVESTOR')), isTrue);
      expect(
        isInvestorAccount(AuthState(user: const {'role': 'customer'})),
        isFalse,
      );
      expect(isInvestorAccount(AuthState(role: 'cp')), isFalse);
      expect(isInvestorAccount(AuthState()), isFalse);
    });
  });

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

  Future<void> openList(WidgetTester tester, String role) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 1400);
    addTearDown(tester.view.reset);
    final api = _FakeApi();
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const ProjectListScreen()),
        GoRoute(
          path: '/investor/projects/:id',
          builder: (_, state) => Scaffold(
            body: Text(
              'INVESTOR PAGE ${state.pathParameters['id']} '
              '${(state.extra as Map?)?['title']}',
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => _FixedAuth(api, role)),
          projectsProvider.overrideWith((ref) async => const [_skai]),
          projectFiltersProvider.overrideWith((ref) async => _filters),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> tapCard(WidgetTester tester) async {
    await tester.tap(find.textContaining('SKAI', findRichText: true).first);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  testWidgets('investor: the Properties list opens the investor page', (
    tester,
  ) async {
    await openList(tester, 'investor');
    await tapCard(tester);
    expect(find.text('INVESTOR PAGE $_id SKAI'), findsOneWidget);
    expect(find.byType(ProjectDetailScreen), findsNothing);
  });

  testWidgets('customer: still the customer page', (tester) async {
    await openList(tester, 'customer');
    await tapCard(tester);
    tester.takeException();
    expect(find.textContaining('INVESTOR PAGE'), findsNothing);
    expect(find.byType(ProjectDetailScreen), findsOneWidget);
  });
}
