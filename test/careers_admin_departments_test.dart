import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/careers/careers_screen.dart';

/// Careers filter chips come from the admin's published jobs: ALL, then each
/// job's department. They were a fixed list (SALES, HR, MARKETING, PROJECT
/// MANAGEMENT, OPERATIONS), so the live Site Engineer job (Construction) was
/// only under ALL and HR was always empty (found Dec 24, 2026).
class _FakeApi extends ApiClient {
  _FakeApi(this.jobs) : super(baseUrl: 'http://localhost');
  final List<Map<String, dynamic>> jobs;

  Response _ok(dynamic data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getJobs() async => _ok(jobs);

  @override
  Future<Response> getCmsPage(
    String slug, {
    String? ifNoneMatch,
    String portal = 'guest',
  }) async => _ok(const {});
}

/// The live jobs (GET /api/careers/jobs, Dec 24, 2026), in its order.
const _live = [
  {'_id': 'j1', 'title': 'Senior Sales Executive', 'department': 'Sales'},
  {'_id': 'j2', 'title': 'Graphic Designer', 'department': 'Marketing'},
  {'_id': 'j3', 'title': 'social media marketing', 'department': 'Marketing'},
  {'_id': 'j4', 'title': 'Site Engineer', 'department': 'Construction'},
  {'_id': 'j5', 'title': 'CRM Manager', 'department': 'Operations'},
];

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('careerCategories', () {
    test('ALL, then each department once, in the jobs order', () {
      expect(careerCategories(_live), [
        'ALL',
        'SALES',
        'MARKETING',
        'CONSTRUCTION',
        'OPERATIONS',
      ]);
    });

    test('spacing and case do not make a second chip', () {
      expect(
        careerCategories([
          {'department': 'Sales'},
          {'department': ' sales '},
          {'department': 'SALES'},
        ]),
        ['ALL', 'SALES'],
      );
    });

    test('no jobs, or jobs with no department: ALL only', () {
      expect(careerCategories(const []), ['ALL']);
      expect(
        careerCategories([
          {'department': ''},
          {'title': 'x'},
          'not a job',
        ]),
        ['ALL'],
      );
    });
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_FakeApi(_live))],
        child: const MaterialApp(home: CareersScreen()),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> closeTest(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  }

  /// The sideways chip row (the job cards also show their department).
  final chipRow = find.byWidgetPredicate(
    (w) => w is ListView && w.scrollDirection == Axis.horizontal,
  );
  Finder chip(String label) =>
      find.descendant(of: chipRow, matching: find.text(label));

  /// The row builds only the chips on screen: bring [label] into view.
  Future<void> showChip(WidgetTester tester, String label) async {
    await tester.scrollUntilVisible(
      chip(label),
      120,
      scrollable: find.descendant(
        of: chipRow,
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pump();
  }

  testWidgets("the chips are the admin's departments", (tester) async {
    await open(tester);
    for (final label in [
      'ALL',
      'SALES',
      'MARKETING',
      'CONSTRUCTION',
      'OPERATIONS',
    ]) {
      await showChip(tester, label);
      expect(chip(label), findsOneWidget, reason: label);
    }
    expect(find.text('HR'), findsNothing);
    expect(find.text('PROJECT MANAGEMENT'), findsNothing);
    await closeTest(tester);
  });

  testWidgets('CONSTRUCTION lists the Site Engineer job only', (tester) async {
    await open(tester);
    await showChip(tester, 'CONSTRUCTION');
    await tester.tap(chip('CONSTRUCTION'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Site Engineer'.toUpperCase()), findsWidgets);
    expect(find.textContaining('CRM MANAGER'), findsNothing);
    expect(find.textContaining('GRAPHIC DESIGNER'), findsNothing);

    await showChip(tester, 'MARKETING');
    await tester.tap(chip('MARKETING'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('GRAPHIC DESIGNER'), findsWidgets);
    expect(find.textContaining('SOCIAL MEDIA MARKETING'), findsWidgets);
    expect(find.textContaining('SITE ENGINEER'), findsNothing);
    expect(tester.takeException(), isNull);
    await closeTest(tester);
  });
}
