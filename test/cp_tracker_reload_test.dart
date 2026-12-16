import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/cp_shell_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_tracker_leads_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_tracker_screen.dart';

/// Partner > Success Pipeline: the numbers reload when the page opens or the
/// app comes back, and a card's main badge is the lead's status.
class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://localhost');

  int interested = 61;
  int loads = 0;
  bool fail = false;

  /// Holds back the next tracker answer, as a slow network would.
  Completer<void>? hold;
  List<Map<String, dynamic>> cards = [];

  Response _ok(Map<String, dynamic> body) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, ...body},
  );

  @override
  Future<Response> getCpTracker({Map<String, dynamic>? queryParameters}) async {
    loads++;
    final answer = _ok({
      'data': cards,
      'summary': {
        'leadCounts': {
          'visits': 41,
          'interested': interested,
          'notInterested': 42,
          'closed': 43,
        },
      },
    });
    if (fail) throw Exception('offline');
    final h = hold;
    hold = null;
    await h?.future;
    return answer;
  }

  @override
  Future<Response> getLeads({Map<String, dynamic>? queryParameters}) async =>
      _ok({'data': const []});
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  late ProviderContainer container;
  void openTab(int i) =>
      container.read(cpNavigationIndexProvider.notifier).state = i;

  Future<_FakeApi> pump(
    WidgetTester tester, {
    bool inShell = true,
    bool dark = false,
    double width = 800,
    List<Map<String, dynamic>> cards = const [],
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = Size(width, 1600);
    addTearDown(tester.view.reset);
    final api = _FakeApi()..cards = cards;
    container = ProviderContainer(
      overrides: [apiClientProvider.overrideWithValue(api)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: dark ? M4Theme.darkTheme : M4Theme.lightTheme,
          home: CpTrackerScreen(embeddedInShell: inShell),
        ),
      ),
    );
    await settle(tester);
    return api;
  }

  void leaveAndReturn(WidgetTester tester) {
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
  }

  testWidgets('opening the tab reloads the numbers, every time', (
    tester,
  ) async {
    final api = await pump(tester);
    expect(api.loads, 1);
    for (final n in [62, 63]) {
      api.interested = n;
      openTab(1);
      await tester.pump();
      // No spinner over the page, though there are no cards.
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await settle(tester);
      expect(find.text('$n'), findsOneWidget);
      openTab(0);
      await settle(tester);
    }
    expect(api.loads, 3, reason: 'leaving the tab loads nothing');
  });

  testWidgets('coming back to the app reloads them, if the page is open', (
    tester,
  ) async {
    final api = await pump(tester);
    leaveAndReturn(tester);
    await settle(tester);
    expect(api.loads, 1, reason: 'another tab is open');

    openTab(1);
    await settle(tester);
    api.interested = 62;
    leaveAndReturn(tester);
    await settle(tester);
    expect(api.loads, 3);
    expect(find.text('62'), findsOneWidget);
  });

  testWidgets('so does coming back from a page opened on top', (tester) async {
    final api = await pump(tester, inShell: false);
    await tester.tap(find.text('INTERESTED'));
    await settle(tester);
    expect(find.byType(CpTrackerLeadsScreen), findsOneWidget);
    leaveAndReturn(tester);
    await settle(tester);
    expect(api.loads, 1, reason: 'covered');
    api.interested = 62;
    await tester.tap(find.byTooltip('Back').last);
    await settle(tester);
    expect(find.text('62'), findsOneWidget);
    expect(api.loads, 2);
  });

  testWidgets('offline keeps the numbers; a late answer cannot undo new ones', (
    tester,
  ) async {
    final api = await pump(tester, inShell: false);
    api.fail = true;
    leaveAndReturn(tester);
    await settle(tester);
    expect(find.text('61'), findsOneWidget);

    api.fail = false;
    final slow = api.hold = Completer<void>();
    leaveAndReturn(tester); // asks while it is still 61...
    await tester.pump();
    api.interested = 62;
    leaveAndReturn(tester);
    await settle(tester);
    expect(find.text('62'), findsOneWidget);
    slow.complete(); // ...and hears so only now
    await settle(tester);
    expect(find.text('62'), findsOneWidget);
    expect(find.text('61'), findsNothing);
  });

  for (final dark in [false, true]) {
    testWidgets(
      '${dark ? 'dark' : 'light'}: the main badge is the lead status, '
      'the payment stage has its own row',
      (tester) async {
        Future<void> card(Map<String, dynamic> c) =>
            pump(tester, dark: dark, cards: [c]);

        /// The one text in bold [FontWeight.w700] badge style.
        Text badge(String s) => tester
            .widgetList<Text>(find.text(s))
            .firstWhere((t) => t.style?.fontSize == 12.5);

        for (final (raw, shown, color) in [
          ('INTERESTED', 'INTERESTED', CpLeadStatusColors.interested),
          (
            'NOT_INTERESTED',
            'NOT INTERESTED',
            CpLeadStatusColors.notInterested,
          ),
          ('CLOSED', 'CLOSED', CpLeadStatusColors.closed),
          ('VISIT_SCHEDULED', 'VISIT SCHEDULED', null),
        ]) {
          await card({
            'customerName': 'Asha',
            'leadStatus': raw,
            'status': 'Pending',
          });
          final style = badge(shown).style!;
          if (color != null && !dark) expect(style.color, color);
          // Once only: in the PAYMENT row.
          expect(find.text('PENDING'), findsOneWidget);
          await tester.pumpWidget(const SizedBox());
        }

        // No lead status: the payment stage, as on the website.
        await card({'customerName': 'Asha', 'status': 'Pending'});
        expect(find.text('PENDING'), findsNWidgets(2));
      },
    );
  }
}
