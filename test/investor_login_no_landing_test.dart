import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_login_screen.dart';

/// Investor Portal (user's request, 29 Dec 2026): the "ACCESS INVESTOR HUB"
/// landing page is gone. The portal opens straight on the email + password
/// form, whose header is now the landing page's crown badge and INVESTOR
/// PORTAL title (was a briefcase + INVESTOR CREDENTIALS).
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
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  Future<GoRouter> open(WidgetTester t, {double width = 411}) async {
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = Size(width, 914);
    addTearDown(t.view.reset);
    final router = GoRouter(
      initialLocation: '/start',
      routes: [
        GoRoute(
          path: '/start',
          builder: (_, _) => const Scaffold(body: Text('page /start')),
        ),
        GoRoute(
          path: '/home',
          builder: (_, _) => const Scaffold(body: Text('page /home')),
        ),
        GoRoute(
          path: '/investor/login',
          builder: (_, _) => const InvestorLoginScreen(),
        ),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(
            ApiClient(baseUrl: 'http://localhost'),
          ),
        ],
        child: MaterialApp.router(
          theme: M4Theme.lightTheme,
          routerConfig: router,
        ),
      ),
    );
    await settle(t);
    // The sidebar's Investor Portal link pushes the page.
    router.push('/investor/login');
    await settle(t);
    t.takeException(); // the wide test font
    return router;
  }

  testWidgets('opens straight on the form: no landing page', (t) async {
    await open(t);
    expect(find.text('ACCESS INVESTOR HUB'), findsNothing);
    expect(find.text('PREMIUM ACCESS • ELITE DASHBOARD'), findsNothing);
    expect(find.text('INSTITUTIONAL GRADE SECURITY'), findsNothing);
    expect(find.text('SECURE'), findsNothing); // the feature pills
    expect(find.text('REGISTERED EMAIL'), findsOneWidget);
    expect(find.text('SECURE PASSWORD'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.text('LOGIN'), findsOneWidget);
  });

  testWidgets(
    'header = crown + INVESTOR PORTAL, centred like the old landing',
    (t) async {
      await open(t);
      expect(find.text('CREDENTIALS'), findsNothing);
      expect(find.byIcon(LucideIcons.briefcase), findsNothing);
      expect(find.byIcon(LucideIcons.crown), findsOneWidget);
      expect(find.text('INVESTOR'), findsOneWidget);
      expect(find.text('PORTAL'), findsOneWidget);
      expect(find.text('SECURE INSTITUTIONAL ACCESS GATEWAY'), findsOneWidget);

      // Same badge as the landing page had: 96 x 96, in the middle.
      final badge = find.ancestor(
        of: find.byIcon(LucideIcons.crown),
        matching: find.byType(Container),
      );
      expect(t.getSize(badge.first), const Size(96, 96));
      final mid = t.view.physicalSize.width / 2;
      expect(t.getCenter(badge.first).dx, moreOrLessEquals(mid, epsilon: 0.5));
      for (final s in ['INVESTOR', 'PORTAL']) {
        final title = t.widget<Text>(find.text(s));
        expect(title.style?.fontSize, 38, reason: s);
        expect(title.textAlign, TextAlign.center, reason: s);
      }

      // Order: badge, title, subtitle, then the form.
      final badgeY = t.getCenter(badge.first).dy;
      final investorY = t.getCenter(find.text('INVESTOR')).dy;
      final portalY = t.getCenter(find.text('PORTAL')).dy;
      final subY = t
          .getCenter(find.text('SECURE INSTITUTIONAL ACCESS GATEWAY'))
          .dy;
      final emailY = t.getCenter(find.text('REGISTERED EMAIL')).dy;
      expect(badgeY < investorY, isTrue);
      expect(investorY < portalY, isTrue);
      expect(portalY < subY, isTrue);
      expect(subY < emailY, isTrue);
    },
  );

  testWidgets('the ‹ button leaves the page (no step to go back to)', (
    t,
  ) async {
    await open(t);
    await t.tap(find.byIcon(LucideIcons.chevronLeft));
    await settle(t);
    expect(find.byType(InvestorLoginScreen), findsNothing);
    expect(find.text('page /home'), findsOneWidget);
  });

  testWidgets('the whole form fits a tall phone without scrolling', (t) async {
    await open(t);
    // 411 x 914 (moto g45 size): LOGIN fully on screen.
    final login = t.getRect(find.text('LOGIN'));
    expect(login.bottom < 914, isTrue);
  });

  testWidgets('fits a 320 wide phone', (t) async {
    await open(t, width: 320);
    expect(find.text('INVESTOR'), findsOneWidget);
    expect(find.text('LOGIN'), findsOneWidget);
    expect(t.getRect(find.text('INVESTOR')).right <= 320, isTrue);
    // The subtitle stays on one line (centred, a wrapped word sat alone).
    final sub = t.getRect(find.text('SECURE INSTITUTIONAL ACCESS GATEWAY'));
    expect(sub.height < 20, isTrue, reason: '$sub');
    expect(sub.left >= 0 && sub.right <= 320, isTrue, reason: '$sub');
  });
}
