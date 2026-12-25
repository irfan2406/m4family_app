import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/live_sync_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_project_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_project_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/projects/guest_project_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/projects/project_detail_screen.dart';
import 'package:m4_mobile/presentation/widgets/construction_updates.dart';
import 'package:m4_mobile/presentation/widgets/phase_progress_rings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_webview_platform.dart';

/// CONSTRUCTION PROGRESS before the admin has posted any phase (SKAI today:
/// `/progress` answers `data: []`) looks like the website in every portal:
/// this year beside a line, a "NO PROGRESS UPDATES YET" card over the
/// property's name, then PHASE TRACKING with "0 MILESTONES" over a dashed
/// "AWAITING CONSTRUCTION DATA" box — never made-up phases. The first phase
/// saved in admin replaces all of it on a page that is already open.

/// The first phase as the admin would save it: no photo yet, one monthly
/// update with a note.
const Map<String, dynamic> _firstPhase = {
  '_id': 'p1',
  'phaseName': 'Site and Foundation',
  'phaseOrder': 1,
  'progressPercent': 10,
  'status': 'In Progress',
  'images': [],
  'updates': [
    {'month': '2026-12', 'progressPercent': 10, 'note': 'Piling started'},
  ],
  'updatedAt': '2026-12-25T05:00:00.000Z',
};

class _FakeApiClient extends ApiClient {
  _FakeApiClient({required this.project}) : super(baseUrl: 'http://localhost');

  final Map<String, dynamic> project;

  /// What the progress endpoint answers; a test changes it to play an admin
  /// edit.
  List<Map<String, dynamic>> phases = [];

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
  Future<Response> getProjectProgress(String id) async => _ok(
    '/api/catalog/projects/$id/progress',
    [for (final p in phases) Map<String, dynamic>.from(p)],
  );

  @override
  Future<Response> getCpEmployees() async => _ok('/api/cp/employees', const []);
}

/// Signed in without touching the real token check.
class _FixedAuth extends AuthNotifier {
  _FixedAuth(super.api, Map<String, dynamic> user) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: user,
      bootstrapped: true,
    );
  }
}

Finder _inUpdates(String text) => find.descendant(
  of: find.byType(ConstructionUpdates),
  matching: find.text(text),
);

Finder _inRings(String text) => find.descendant(
  of: find.byType(PhaseProgressRings),
  matching: find.text(text),
);

Widget _host(Widget child, {Brightness brightness = Brightness.light}) =>
    MaterialApp(
      theme: ThemeData(brightness: brightness),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: child,
        ),
      ),
    );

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

  group('the shared widgets', () {
    testWidgets('no phase: this year, then NO PROGRESS UPDATES YET over the '
        'property name', (tester) async {
      await tester.pumpWidget(
        _host(
          ConstructionUpdates(
            projectTitle: 'Skai',
            phases: const [],
            resolveUrl: (u) => u,
            onOpenGallery: (_, _) {},
          ),
        ),
      );
      expect(_inUpdates('${DateTime.now().year}'), findsOneWidget);
      expect(_inUpdates('NO PROGRESS UPDATES YET'), findsOneWidget);
      expect(_inUpdates('SKAI'), findsOneWidget);
      // No card row, arrows or "photo coming soon" for phases that do not
      // exist.
      expect(find.byType(PageView), findsNothing);
      expect(find.text('PHOTO COMING SOON'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no phase: AWAITING CONSTRUCTION DATA, no rings', (
      tester,
    ) async {
      for (final brightness in Brightness.values) {
        await tester.pumpWidget(
          _host(const PhaseProgressRings(phases: []), brightness: brightness),
        );
        expect(_inRings('AWAITING CONSTRUCTION DATA'), findsOneWidget);
        final painters = find
            .descendant(
              of: find.byType(PhaseProgressRings),
              matching: find.byType(CustomPaint),
            )
            .evaluate()
            .map((e) => (e.widget as CustomPaint).painter);
        expect(painters.whereType<SegmentedRingPainter>(), isEmpty);
        // The box spans the row, like the rings it stands in for.
        final box = tester.getSize(
          find.descendant(
            of: find.byType(PhaseProgressRings),
            matching: find.byType(CustomPaint),
          ),
        );
        expect(box.width, 800 - 48);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('the first phase replaces both empty states', (tester) async {
      Widget page(List<Map<String, dynamic>> phases) => _host(
        Column(
          children: [
            ConstructionUpdates(
              projectTitle: 'SKAI',
              phases: phases,
              resolveUrl: (u) => u,
              onOpenGallery: (_, _) {},
            ),
            PhaseProgressRings(phases: phases),
          ],
        ),
      );
      await tester.pumpWidget(page(const []));
      expect(find.text('NO PROGRESS UPDATES YET'), findsOneWidget);
      expect(find.text('AWAITING CONSTRUCTION DATA'), findsOneWidget);

      await tester.pumpWidget(page([Map.of(_firstPhase)]));
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.text('NO PROGRESS UPDATES YET'), findsNothing);
      expect(find.text('AWAITING CONSTRUCTION DATA'), findsNothing);
      expect(_inUpdates('DECEMBER 2026'), findsOneWidget);
      expect(_inUpdates('Piling started'), findsOneWidget);
      expect(_inRings('SITE AND FOUNDATION'), findsOneWidget);
      expect(_inRings('10%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('every portal, SKAI with no phase yet', () {
    const id = '6a9e9bd4b157e4ba0c6fc225';
    const project = <String, dynamic>{
      '_id': id,
      'title': 'SKAI',
      'description': 'A project.',
      'location': 'Mumbai',
      'completion': 0,
      'estimatedCompletionDate': '',
    };

    final portals = <String, Widget Function()>{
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

    for (final entry in portals.entries) {
      testWidgets('${entry.key}: website empty state, then a live admin edit '
          'shows the first phase', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(411, 900);
        addTearDown(tester.view.reset);

        // Every error the page reports, in full. The construction section
        // must cause none; anything else on these large pages that only fails
        // under the test harness (no image cache database, the test font's
        // wide glyphs) is printed, not blamed on it.
        final errors = <FlutterErrorDetails>[];
        final previousOnError = FlutterError.onError;
        FlutterError.onError = (details) {
          errors.add(details);
          previousOnError?.call(details);
        };
        addTearDown(() => FlutterError.onError = previousOnError);
        void expectNoSectionErrors() {
          tester.takeException(); // reported below, in full
          final ours = <String>[];
          for (final d in errors) {
            final report = d.toString();
            if (report.contains('construction_updates.dart') ||
                report.contains('phase_progress_rings.dart')) {
              ours.add(report);
            } else {
              debugPrint(
                '[${entry.key}] not from the section: '
                '${d.exceptionAsString().split('\n').first}',
              );
            }
          }
          errors.clear();
          expect(ours, isEmpty, reason: ours.join('\n\n'));
        }

        final api = _FakeApiClient(project: project);
        late ProviderContainer container;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              apiClientProvider.overrideWithValue(api),
              authProvider.overrideWith(
                (ref) => _FixedAuth(api, const {
                  'fullName': 'Asha Rao',
                  'phone': '9876543210',
                }),
              ),
            ],
            child: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                return MaterialApp(home: entry.value());
              },
            ),
          ),
        );
        // The fake API answers in microtasks; pages carry entrance animations
        // that never settle, so pump by hand.
        Future<void> settle() async {
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 300));
          }
        }

        await settle();
        await tester.scrollUntilVisible(
          find.text('AWAITING CONSTRUCTION DATA'),
          240,
          scrollable: find.byType(Scrollable).first,
          maxScrolls: 80,
        );
        await tester.pump(const Duration(milliseconds: 300));

        // As on the website.
        expect(_inUpdates('${DateTime.now().year}'), findsOneWidget);
        expect(_inUpdates('NO PROGRESS UPDATES YET'), findsOneWidget);
        expect(_inUpdates('SKAI'), findsOneWidget);
        expect(find.text('0 MILESTONES'), findsOneWidget);
        expect(_inRings('AWAITING CONSTRUCTION DATA'), findsOneWidget);
        expect(
          find.textContaining(
            'Each phase is handled with precision to meet our luxury '
            'standards and timeline.',
          ),
          findsOneWidget,
        );
        // Never made-up phases or the old wording.
        for (final gone in const [
          'FOUNDATION',
          'STRUCTURE & HANDOVER',
          'NO PHASES RECORDED',
          '2 MILESTONES',
        ]) {
          expect(find.text(gone), findsNothing, reason: gone);
        }
        expectNoSectionErrors();

        // The admin saves SKAI's first phase; the 10-second check reports
        // the catalog changed (a phase save bumps the project's updatedAt).
        api.phases = [Map.of(_firstPhase)];
        container.read(liveSyncProvider.notifier).state = const LiveSyncEvent(
          1,
          {SyncTopic.catalog},
        );
        await settle();

        expect(find.text('NO PROGRESS UPDATES YET'), findsNothing);
        expect(find.text('AWAITING CONSTRUCTION DATA'), findsNothing);
        expect(find.text('0 MILESTONES'), findsNothing);
        expect(find.text('1 MILESTONES'), findsOneWidget);
        expect(_inUpdates('DECEMBER 2026'), findsOneWidget);
        expect(_inUpdates('Piling started'), findsOneWidget);
        expect(_inRings('SITE AND FOUNDATION'), findsOneWidget);
        expect(_inRings('10%'), findsOneWidget);
        expectNoSectionErrors();
        FlutterError.onError = previousOnError;
      });
    }
  });
}
