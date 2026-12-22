import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/main.dart';
import 'package:m4_mobile/presentation/providers/cp_shell_provider.dart';
import 'package:m4_mobile/presentation/providers/investor_shell_provider.dart';
import 'package:m4_mobile/presentation/screens/about/about_screen.dart';
import 'package:m4_mobile/presentation/widgets/cp_bottom_nav.dart';
import 'package:m4_mobile/presentation/widgets/guest_main_shell.dart';
import 'package:m4_mobile/presentation/widgets/investor_bottom_nav.dart';
import 'package:m4_mobile/presentation/widgets/main_shell.dart';
import 'package:m4_mobile/presentation/widgets/navigation_pill.dart';
import 'package:m4_mobile/presentation/widgets/shell_back.dart';

import '../support/fake_webview_platform.dart';
import 'sweep_support.dart';

/// The phone's Back button in the real app, in all four portals.
///
/// Reported: Back on a tab closed the whole app (guest, partner and investor
/// had no Back handling at all), and tab pages' own ← arrows jumped to Home
/// instead of the page the user came from.
class _Portal {
  const _Portal(this.name, this.role, this.tabs, this.whoWeAre, this.page);
  final String name;
  final String? role;
  final StateProvider<int> tabs;
  final int whoWeAre;

  /// A page opened on top of the tabs.
  final String page;
}

final _portals = [
  _Portal('guest', null, guestNavigationProvider, 2, '/communities/mazgaon'),
  _Portal(
    'customer',
    'customer',
    navigationProvider,
    NavigationPill.whoWeAreTab,
    '/communities/mazgaon',
  ),
  _Portal(
    'partner',
    'cp',
    cpNavigationIndexProvider,
    CpBottomNav.whoWeAreTab,
    '/cp/communities/mazgaon',
  ),
  _Portal(
    'investor',
    'investor',
    investorNavigationIndexProvider,
    InvestorBottomNav.whoWeAreTab,
    '/investor/communities/mazgaon',
  ),
];

void main() {
  for (final p in _portals) {
    testWidgets('${p.name}: Back goes to the previous page, never '
        'straight out of the app', (tester) async {
      await runIgnoringFontFetch(() async {
        GoogleFonts.config.allowRuntimeFetching = false;
        installFakeWebViewPlatform();
        mockSweepPlugins();
        // Count "close the app" requests instead of closing anything.
        final exits = <String>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'SystemNavigator.pop') exits.add(call.method);
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(412, 915);
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: sweepOverrides(p.role),
            child: const M4FamilyApp(),
          ),
        );
        await sweepFrames(tester, 6);
        final router = GoRouter.of(
          tester.element(find.byType(Navigator).first),
        );
        final container = ProviderScope.containerOf(
          tester.element(find.byType(MaterialApp)),
        );
        router.go('/home');
        await sweepFrames(tester, 6);

        int tab() => container.read(p.tabs);
        Future<void> open(int t) async {
          container.read(p.tabs.notifier).state = t;
          await sweepFrames(tester, 4);
        }

        Future<void> back() async {
          await tester.binding.handlePopRoute();
          await sweepFrames(tester, 3);
        }

        // The top page (a pushed page is the last match).
        String location() =>
            router.routerDelegate.currentConfiguration.last.matchedLocation;

        // Home → Properties → Who We Are, then Back twice: the same way back.
        await open(1);
        await open(p.whoWeAre);
        await back();
        expect(tab(), 1, reason: 'Who We Are → back to Properties');
        await back();
        expect(tab(), 0, reason: 'Properties → back to Home');
        expect(exits, isEmpty, reason: 'the app must not close on a tab');

        // A page opened on top of a tab: Back closes just that page.
        await open(1);
        router.push(p.page);
        await sweepFrames(tester, 6);
        expect(location(), p.page);
        await back();
        expect(location(), '/home');
        expect(tab(), 1, reason: 'back on the same tab as before');

        // The side menu: Back closes it and stays on the page.
        final shell = tester.state<ScaffoldState>(find.byType(Scaffold).first);
        shell.openDrawer();
        await sweepFrames(tester, 4);
        expect(shell.isDrawerOpen, isTrue);
        await back();
        expect(shell.isDrawerOpen, isFalse);
        expect(tab(), 1);
        expect(exits, isEmpty);

        // The page's own ← arrow does the same as the phone's Back button.
        await open(p.whoWeAre);
        await tester.tap(
          find.descendant(
            of: find.byType(AboutScreen),
            matching: find.byIcon(LucideIcons.arrowLeft),
          ),
        );
        await sweepFrames(tester, 3);
        expect(tab(), 1, reason: '← on Who We Are → back to Properties');

        // On Home: the first press only warns, the second closes the app.
        await back();
        expect(tab(), 0);
        await back();
        expect(find.text(ShellBackScope.exitMessage), findsOneWidget);
        expect(exits, isEmpty, reason: 'one press on Home must not close');
        await back();
        expect(exits, ['SystemNavigator.pop']);

        await tester.pumpWidget(const SizedBox());
        await sweepFrames(tester, 30);
      });
    }, timeout: const Timeout(Duration(minutes: 5)));
  }
}
