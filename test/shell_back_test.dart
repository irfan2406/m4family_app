import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m4_mobile/presentation/widgets/shell_back.dart';

/// The rules of the shared Back handler used by all four portals' tab pages
/// (the real portals are checked in test/sweep/back_button_test.dart).
final _tab = StateProvider<int>((ref) => 0);

void main() {
  late List<String> exits;
  late ProviderContainer container;

  setUp(() {
    exits = [];
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'SystemNavigator.pop') exits.add(call.method);
          return null;
        });
  });

  tearDown(() {
    TestWidgetsFlutterBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Future<void> pumpShell(
    WidgetTester tester, {
    int Function(int current)? fallback,
    int initialTab = 0,
  }) async {
    container = ProviderContainer();
    addTearDown(container.dispose);
    // Already on this tab when the frame appears: nothing remembered yet.
    container.read(_tab.notifier).state = initialTab;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => ShellBackScope(
              tabProvider: _tab,
              drawerOpen: false,
              fallback: fallback,
              child: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => ShellBackScope.goBack(context),
                    child: Text('tab ${ref.watch(_tab)}'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> open(WidgetTester tester, int t) async {
    container.read(_tab.notifier).state = t;
    await tester.pump();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pump();
  }

  int tab() => container.read(_tab);

  testWidgets('retraces the visited tabs, each tab once', (tester) async {
    await pumpShell(tester);
    for (final t in [1, 2, 1, 3]) {
      await open(tester, t);
    }
    // Visited 0 → 1 → 2 → 1 → 3: back goes 1, 2, 0 (1 is not repeated).
    await back(tester);
    expect(tab(), 1);
    await back(tester);
    expect(tab(), 2);
    await back(tester);
    expect(tab(), 0);
    expect(exits, isEmpty);
  });

  testWidgets('with nothing remembered, a tab goes Home', (tester) async {
    await pumpShell(tester, initialTab: 4);
    await back(tester);
    expect(tab(), 0);
    expect(exits, isEmpty);
  });

  testWidgets('the fallback is used when nothing is remembered', (
    tester,
  ) async {
    // Customer: a sidebar page still returns to what opened it.
    await pumpShell(tester, initialTab: 5, fallback: (current) => 3);
    await back(tester);
    expect(tab(), 3);
  });

  testWidgets('Home: one press warns, a second within 1.5 s closes the app', (
    tester,
  ) async {
    await pumpShell(tester);
    await back(tester);
    expect(find.text(ShellBackScope.exitMessage), findsOneWidget);
    expect(exits, isEmpty);
    await back(tester);
    expect(exits, ['SystemNavigator.pop']);
  });

  testWidgets('a second press after the 1.5 s window only warns again', (
    tester,
  ) async {
    await pumpShell(tester);
    await back(tester);
    await tester.pump(const Duration(milliseconds: 1600));
    expect(find.text(ShellBackScope.exitMessage), findsNothing);
    await back(tester);
    expect(exits, isEmpty);
    expect(find.text(ShellBackScope.exitMessage), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('a tab change in between starts the exit check over', (
    tester,
  ) async {
    await pumpShell(tester);
    await back(tester); // warns
    await open(tester, 1);
    await back(tester); // back to Home, not an exit
    expect(tab(), 0);
    expect(exits, isEmpty);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('a page\'s own ← arrow takes the same step back', (tester) async {
    await pumpShell(tester);
    await open(tester, 2);
    await open(tester, 3);
    await tester.tap(find.text('tab 3'));
    await tester.pump();
    expect(tab(), 2);
  });

  testWidgets('outside a portal, goBack reports false', (tester) async {
    late bool handled;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => handled = ShellBackScope.goBack(context),
            child: const Text('arrow'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('arrow'));
    expect(handled, isFalse);
  });

  testWidgets('a page opened on top is closed by Back, tabs unchanged', (
    tester,
  ) async {
    await pumpShell(tester);
    await open(tester, 2);
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('detail')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('detail'), findsOneWidget);
    await back(tester);
    await tester.pumpAndSettle();
    expect(find.text('detail'), findsNothing);
    expect(tab(), 2);
    expect(exits, isEmpty);
  });
}
