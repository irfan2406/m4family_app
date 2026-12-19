import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:m4_mobile/core/utils/cp_home_redirect.dart';
import 'package:m4_mobile/presentation/providers/cp_shell_provider.dart';

/// Buttons that still go to `/cp/dashboard` (an old page with a stock photo)
/// open the partner Home tab.
void main() {
  late ProviderContainer container;

  Future<GoRouter> pump(
    WidgetTester tester, {
    String initial = '/cp/change-password',
  }) async {
    final router = GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(
          path: '/home',
          builder: (_, _) => Consumer(
            builder: (_, ref, _) =>
                Text('home tab ${ref.watch(cpNavigationIndexProvider)}'),
          ),
        ),
        // As in main.dart.
        GoRoute(path: '/cp/dashboard', redirect: cpHomeRedirect),
        GoRoute(
          path: '/cp/change-password',
          builder: (context, _) => TextButton(
            // What the change password page does when it cannot go back.
            onPressed: () => context.go('/cp/dashboard'),
            child: const Text('back'),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets('a button sending a partner there opens the Home tab', (
    tester,
  ) async {
    final router = await pump(tester);
    container.read(cpNavigationIndexProvider.notifier).state = 4; // Profile
    await tester.tap(find.text('back'));
    await tester.pumpAndSettle();
    expect(find.text('home tab 0'), findsOneWidget);
    expect(router.routerDelegate.currentConfiguration.uri.path, '/home');
  });

  testWidgets('opening the app at that address does the same', (tester) async {
    final router = await pump(tester, initial: '/cp/dashboard');
    expect(find.text('home tab 0'), findsOneWidget);
    expect(router.routerDelegate.currentConfiguration.uri.path, '/home');
    expect(tester.takeException(), isNull);
  });
}
