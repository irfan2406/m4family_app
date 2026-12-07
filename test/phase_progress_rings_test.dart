import 'dart:ui' as ui;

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
import 'package:m4_mobile/presentation/widgets/phase_progress_rings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_webview_platform.dart';

/// PHASE TRACKING draws one segmented progress ring per construction phase
/// (shared `PhaseProgressRings`) in all four portals, and an admin change to a
/// phase shows on a page that is already open, without reopening it.

/// The four phases the live API returns for Clédor, in its own field names.
List<Map<String, dynamic>> _phases({int foundation = 0, int structural = 0}) =>
    [
      {
        '_id': 'p1',
        'phaseName': 'Site and Foundation',
        'phaseOrder': 1,
        'progressPercent': foundation,
        'status': 'In Progress',
        'images': const [],
        'updates': const [],
      },
      {
        '_id': 'p2',
        'phaseName': 'Structural',
        'phaseOrder': 2,
        'progressPercent': structural,
        'status': 'Upcoming',
        'images': const [],
        'updates': const [],
      },
      {
        '_id': 'p3',
        'phaseName': 'MEP',
        'phaseOrder': 3,
        'progressPercent': 0,
        'status': 'Upcoming',
        'images': const [],
        'updates': const [],
      },
      {
        '_id': 'p4',
        'phaseName': 'FINISHING',
        'phaseOrder': 4,
        'progressPercent': 0,
        'status': 'Upcoming',
        'images': const [],
        'updates': const [],
      },
    ];

class _FakeApiClient extends ApiClient {
  _FakeApiClient({required this.project, required this.phases})
    : super(baseUrl: 'http://localhost');

  final Map<String, dynamic> project;

  /// What the progress endpoint answers; tests change it to play an admin edit.
  List<Map<String, dynamic>> phases;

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

Finder get _rings => find.byType(PhaseProgressRings);

Finder _inRings(String text) =>
    find.descendant(of: _rings, matching: find.text(text));

/// The filled-segment counts of the rings, left to right.
List<int> _filled(WidgetTester tester) => [
  for (final e
      in find
          .descendant(of: _rings, matching: find.byType(CustomPaint))
          .evaluate())
    if ((e.widget as CustomPaint).painter is SegmentedRingPainter)
      ((e.widget as CustomPaint).painter as SegmentedRingPainter).filled,
];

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

  group('the ring widget', () {
    test('fills whole segments, at least one once started, all at 100', () {
      expect(PhaseProgressRings.segments, 20);
      expect(PhaseProgressRings.filledSegments(0), 0);
      expect(PhaseProgressRings.filledSegments(-5), 0);
      expect(PhaseProgressRings.filledSegments(1), 1);
      expect(PhaseProgressRings.filledSegments(8), 1);
      expect(PhaseProgressRings.filledSegments(10), 2);
      expect(PhaseProgressRings.filledSegments(79), 15);
      expect(PhaseProgressRings.filledSegments(99), 19);
      expect(PhaseProgressRings.filledSegments(100), 20);
      expect(PhaseProgressRings.filledSegments(150), 20);
    });

    test('reads the percentage from number or text, clamped to 0–100', () {
      expect(PhaseProgressRings.percentOf({'progressPercent': 42}), 42);
      expect(PhaseProgressRings.percentOf({'progressPercent': '57'}), 57);
      expect(PhaseProgressRings.percentOf({'progress': 12.6}), 13);
      expect(PhaseProgressRings.percentOf({'progressPercent': 140}), 100);
      expect(PhaseProgressRings.percentOf({'progressPercent': null}), 0);
      expect(PhaseProgressRings.percentOf(const {}), 0);
    });

    Future<void> pumpRings(
      WidgetTester tester,
      List<Map<String, dynamic>> phases, {
      double width = 329,
      double textScale = 1,
      Brightness brightness = Brightness.light,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
            child: Scaffold(
              body: Center(
                child: SizedBox(
                  width: width,
                  child: PhaseProgressRings(phases: phases),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('one ring per phase in phase order: %, name and status', (
      tester,
    ) async {
      // Shuffled on purpose: the rings follow phaseOrder.
      final phases = _phases(foundation: 79, structural: 8);
      await pumpRings(tester, [phases[2], phases[0], phases[3], phases[1]]);

      expect(_filled(tester), [15, 1, 0, 0]);
      for (final t in ['79%', '8%', 'SITE AND FOUNDATION', 'STRUCTURAL']) {
        expect(_inRings(t), findsOneWidget, reason: t);
      }
      expect(_inRings('0%'), findsNWidgets(2));
      expect(_inRings('IN PROGRESS'), findsOneWidget);
      expect(_inRings('UPCOMING'), findsNWidgets(3));
      // Left to right in phase order.
      final xs = [
        for (final t in [
          'SITE AND FOUNDATION',
          'STRUCTURAL',
          'MEP',
          'FINISHING',
        ])
          tester.getCenter(_inRings(t)).dx,
      ];
      expect(xs, [...xs]..sort());
    });

    testWidgets('four phases share the width with no overflow, any text size', (
      tester,
    ) async {
      for (final width in [280.0, 329.0, 380.0]) {
        for (final scale in [1.0, 1.3, 2.0]) {
          await pumpRings(
            tester,
            _phases(foundation: 100, structural: 45),
            width: width,
            textScale: scale,
          );
          expect(tester.takeException(), isNull, reason: '$width @ $scale');
          expect(find.byType(SingleChildScrollView), findsNothing);
          final rings = find.descendant(
            of: _rings,
            matching: find.byWidgetPredicate(
              (w) => w is CustomPaint && w.painter is SegmentedRingPainter,
            ),
          );
          expect(rings, findsNWidgets(4));
          final left = tester.getTopLeft(_rings).dx;
          final right = tester.getTopRight(_rings).dx;
          for (final e in rings.evaluate()) {
            final box = tester.getRect(find.byWidget(e.widget));
            expect(box.left, greaterThanOrEqualTo(left));
            expect(box.right, lessThanOrEqualTo(right));
            expect(box.width, box.height); // round, not squashed
          }
        }
      }
    });

    testWidgets('more than four phases scroll sideways', (tester) async {
      final five = [
        ..._phases(),
        {
          'phaseName': 'Handover',
          'phaseOrder': 5,
          'progressPercent': 0,
          'status': 'Upcoming',
        },
      ];
      await pumpRings(tester, five);
      expect(tester.takeException(), isNull);
      expect(
        find.descendant(
          of: _rings,
          matching: find.byType(SingleChildScrollView),
        ),
        findsOneWidget,
      );
      expect(_filled(tester).length, 5);
    });

    testWidgets('dark mode draws white rings', (tester) async {
      await pumpRings(
        tester,
        _phases(foundation: 50),
        brightness: Brightness.dark,
      );
      final painter = find
          .descendant(of: _rings, matching: find.byType(CustomPaint))
          .evaluate()
          .map((e) => (e.widget as CustomPaint).painter)
          .whereType<SegmentedRingPainter>()
          .first;
      expect(painter.color, Colors.white);
      expect(painter.filled, 10);
    });

    testWidgets('a new value from the server moves the ring', (tester) async {
      await pumpRings(tester, _phases(foundation: 10));
      expect(_filled(tester).first, 2);
      await pumpRings(tester, _phases(foundation: 60));
      expect(_inRings('60%'), findsOneWidget);
      expect(_filled(tester).first, 12);
    });

    test('the painter draws 20 blocks and repaints only on change', () {
      SegmentedRingPainter p(int filled, [Color c = Colors.black]) =>
          SegmentedRingPainter(
            filled: filled,
            color: c,
            trackColor: Colors.black12,
          );
      expect(p(3).shouldRepaint(p(3)), isFalse);
      expect(p(3).shouldRepaint(p(4)), isTrue);
      expect(p(3).shouldRepaint(p(3, Colors.white)), isTrue);

      final recorder = ui.PictureRecorder();
      p(5).paint(ui.Canvas(recorder), const Size(64, 64));
      recorder.endRecording();
    });
  });

  group('every portal', () {
    const id = '6a98267d991fdadba71e825d';
    const project = <String, dynamic>{
      '_id': id,
      'title': 'Clédor',
      'description': 'A project.',
      'location': 'Mazgaon, Mumbai',
      'completion': 0,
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
      testWidgets('${entry.key}: rings, then a live admin edit updates them', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(411, 900);
        addTearDown(tester.view.reset);

        // Every error the page reports, in full (which widget, which file).
        // The rings must cause none; anything else on these large pages that
        // only fails under the test harness (no image cache database, the
        // test font's wide glyphs) is printed, not blamed on the rings.
        final errors = <FlutterErrorDetails>[];
        final previousOnError = FlutterError.onError;
        FlutterError.onError = (details) {
          errors.add(details);
          previousOnError?.call(details);
        };
        addTearDown(() => FlutterError.onError = previousOnError);
        void expectNoRingErrors() {
          tester.takeException(); // reported below, in full
          final ours = <String>[];
          for (final d in errors) {
            final report = d.toString();
            if (report.contains('phase_progress_rings.dart')) {
              ours.add(report);
            } else {
              debugPrint(
                '[${entry.key}] not from the rings: '
                '${d.exceptionAsString().split('\n').first}',
              );
            }
          }
          errors.clear();
          expect(ours, isEmpty, reason: ours.join('\n\n'));
        }

        final api = _FakeApiClient(project: project, phases: _phases());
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
        // The fake API answers in microtasks, so plain frames are enough —
        // no real-time waits, which would let Google Fonts' asset lookups
        // fail mid-test (fonts are not bundled under the test harness).
        Future<void> settle() async {
          // Pages carry entrance animations that never settle: pump by hand.
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 300));
          }
        }

        await settle();
        await tester.scrollUntilVisible(
          _rings,
          240,
          scrollable: find.byType(Scrollable).first,
          maxScrolls: 80,
        );
        await tester.pump(const Duration(milliseconds: 300));

        expect(_rings, findsOneWidget);
        expect(_filled(tester), [0, 0, 0, 0]);
        expect(_inRings('SITE AND FOUNDATION'), findsOneWidget);
        expect(_inRings('FINISHING'), findsOneWidget);
        expectNoRingErrors();

        // Admin moves Site and Foundation to 45% and Structural to 10%; the
        // 10-second check reports the catalog changed.
        api.phases = _phases(foundation: 45, structural: 10);
        container.read(liveSyncProvider.notifier).state = const LiveSyncEvent(
          1,
          {SyncTopic.catalog},
        );
        await settle();

        expect(_inRings('45%'), findsOneWidget);
        expect(_inRings('10%'), findsOneWidget);
        expect(_filled(tester), [9, 2, 0, 0]);
        expectNoRingErrors();
        FlutterError.onError = previousOnError;
      });
    }
  });
}
