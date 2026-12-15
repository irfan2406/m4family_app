import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/cp_shell_provider.dart';
import 'package:m4_mobile/presentation/providers/investor_shell_provider.dart';
import 'package:m4_mobile/presentation/screens/support/support_screen.dart';
import 'package:m4_mobile/presentation/widgets/main_shell.dart';

/// Support Hub > no back arrow on the Support tab of any portal. Only the bare
/// /support page (opened from a booking, no bottom bar) keeps one.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
  }

  Future<GoRouter> pump(
    WidgetTester t, {
    required String location,
    StateProvider<int>? tab,
    int supportTab = 2,
  }) async {
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = const Size(411, 914);
    addTearDown(t.view.reset);
    final router = GoRouter(
      initialLocation: location,
      routes: [
        GoRoute(
          path: '/home',
          builder: (_, _) => tab == null
              ? const Text('HOME TAB')
              : Consumer(
                  builder: (_, ref, _) => ref.watch(tab) == supportTab
                      ? const SupportScreen()
                      : Text(ref.watch(tab) == 0 ? 'HOME TAB' : 'OTHER TAB'),
                ),
        ),
        GoRoute(
          path: '/support',
          builder: (_, _) => const SupportScreen(showBack: true),
        ),
        GoRoute(path: '/booking', builder: (_, _) => const Text('BOOKING')),
      ],
    );
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(
            ApiClient(baseUrl: 'http://localhost'),
          ),
          if (tab != null) tab.overrideWith((ref) => supportTab),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await settle(t);
    return router;
  }

  final back = find.byIcon(LucideIcons.arrowLeft);

  final portals = {
    'investor': (investorNavigationIndexProvider, 2),
    'customer': (navigationProvider, 2),
    'cp': (cpNavigationIndexProvider, 3),
  };
  for (final MapEntry(key: name, value: (tab, index)) in portals.entries) {
    testWidgets('$name: the Support tab has no back arrow', (t) async {
      await pump(t, location: '/home', tab: tab, supportTab: index);
      expect(find.text('SUPPORT HUB'), findsOneWidget);
      expect(back, findsNothing);
      // The title takes its place, on the page's own left margin.
      expect(t.getRect(find.text('SUPPORT HUB')).left, 24);
      expect(find.byIcon(LucideIcons.menu), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('opened over a page: back returns to that page', (t) async {
    final router = await pump(t, location: '/booking');
    router.push('/support');
    await settle(t);
    await t.tap(back);
    await settle(t);
    expect(find.text('BOOKING'), findsOneWidget);
    expect(find.text('SUPPORT HUB'), findsNothing);
  });

  testWidgets('opened on its own: back goes home', (t) async {
    await pump(t, location: '/support');
    await t.tap(back);
    await settle(t);
    expect(find.text('HOME TAB'), findsOneWidget);
  });
}
