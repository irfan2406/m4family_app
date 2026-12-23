import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_site_visit_screen.dart';
import 'package:m4_mobile/presentation/widgets/wheel_date_time_picker.dart';

/// Reported on a partner's phone: the CP Site Visit date sheet's
/// CANCEL / CONFIRM sat under the phone's own Back / Home / Recent buttons.
/// Android 15 draws the app behind that bar, and the sheet only kept a fixed
/// 20 at the bottom. These tests use that phone's shape: a 360 x 800 screen
/// with a 48-high 3-button bar.
const _navBar = 48.0;
const _screen = Size(360, 800);

void _threeButtonPhone(WidgetTester tester) {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = _screen * 2;
  tester.view.padding = const FakeViewPadding(bottom: _navBar * 2);
  tester.view.viewPadding = const FakeViewPadding(bottom: _navBar * 2);
  addTearDown(tester.view.reset);
}

/// CANCEL and CONFIRM both end above the phone's buttons.
void _expectAboveNavBar(WidgetTester tester) {
  final top = _screen.height - _navBar;
  for (final label in ['CANCEL', 'CONFIRM']) {
    final button = find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
    );
    expect(button, findsOneWidget, reason: label);
    expect(
      tester.getRect(button).bottom,
      lessThanOrEqualTo(top),
      reason: '$label runs under the Back / Home / Recent buttons',
    );
  }
}

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://localhost');

  @override
  Future<Response> getCpEmployees() async => Response(
    requestOptions: RequestOptions(path: '/api/cp/employees'),
    statusCode: 200,
    data: {'status': true, 'data': <dynamic>[]},
  );
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('the shared date sheet stays above a 3-button bar', (
    tester,
  ) async {
    _threeButtonPhone(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showM4DateTimeSheet(
                  ctx,
                  initial: DateTime(2026, 9, 1, 14, 30),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    _expectAboveNavBar(tester);
  });

  testWidgets('CP Site Visit date sheet stays above a 3-button bar', (
    tester,
  ) async {
    _threeButtonPhone(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(_FakeApi()),
          projectsProvider.overrideWith((ref) async => <dynamic>[]),
        ],
        child: const MaterialApp(home: CpSiteVisitScreen()),
      ),
    );
    await tester.pumpAndSettle();
    final field = find.text('SELECT DATE & TIME');
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(find.text('SELECT DATE & TIME'), findsNWidgets(2));
    _expectAboveNavBar(tester);
  });

  test('every date sheet in the app keeps room for the phone buttons', () {
    // Every screen that builds its own date sheet: none may go back to a
    // fixed bottom padding.
    final sheets = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) => f.readAsStringSync().contains('showM4Sheet<DateTime>('))
        .toList();
    // 5 since the unused booking/site_visit_screen.dart was deleted (Dec 23).
    expect(sheets.length, 5);
    for (final f in sheets) {
      final src = f.readAsStringSync();
      final starts = RegExp(
        r'showM4Sheet<DateTime>\(',
      ).allMatches(src).map((m) => m.start);
      for (final s in starts) {
        final head = src.substring(s, (s + 600).clamp(0, src.length));
        expect(
          head.contains('padding: dateSheetPadding(sheetCtx)'),
          isTrue,
          reason: '${f.path} has a date sheet with a fixed bottom padding',
        );
      }
    }
  });
}
