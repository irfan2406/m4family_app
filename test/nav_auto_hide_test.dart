import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_profile_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_profile_screen.dart';
import 'package:m4_mobile/presentation/screens/profile/profile_screen.dart';
import 'package:m4_mobile/presentation/screens/support/help_center_screen.dart';
import 'package:m4_mobile/presentation/widgets/cp_bottom_nav.dart';
import 'package:m4_mobile/presentation/widgets/investor_bottom_nav.dart';
import 'package:m4_mobile/presentation/widgets/m4_bottom_nav.dart';
import 'package:m4_mobile/presentation/widgets/nav_auto_hide.dart';
import 'package:m4_mobile/presentation/widgets/navigation_pill.dart';
import 'package:m4_mobile/presentation/widgets/portal_bottom_nav.dart';

/// Dec 22: on the investor profile, LOG OUT sat under the floating bottom bar
/// (moto g45, 3-button navigation). The pages now leave room for the bar on
/// every phone, and the bar slides away while a page scrolls down.
class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://localhost');

  Response _ok(String path, Object? data) => Response(
    requestOptions: RequestOptions(path: path),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getCurrentUser() async => _ok('/api/auth/me', {
    'fullName': 'Test Person',
    'companyName': 'Test Realty',
    'email': 'test@example.com',
    'role': 'cp',
  });

  @override
  Future<Response> getCpEmployees() async => _ok('/api/cp/employees', []);
}

class _FixedAuth extends AuthNotifier {
  _FixedAuth(super.api, String role) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: {
        '_id': 'u1',
        'role': role,
        'fullName': 'Test Person',
        'email': 'test@example.com',
        'phone': '+91 00000 00000',
      },
      bootstrapped: true,
    );
  }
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

  /// The moto g45 with 3-button navigation: 360dp wide, 48dp button area.
  void phone(WidgetTester tester) {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(360, 800);
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 48);
    addTearDown(tester.view.reset);
  }

  Future<void> frames(WidgetTester tester, [int n = 6]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  // ── The bottom gap on the three profile pages ──────────────────────────

  /// Investor and CP shells: Scaffold.extendBody + bottomNavigationBar.
  Widget extendBodyShell(Widget page, Widget bar) =>
      Scaffold(extendBody: true, body: page, bottomNavigationBar: bar);

  /// Customer shell: the page under a MediaQuery that reserves 80dp, the
  /// pill laid over it (main_shell.dart).
  Widget customerShell(Widget page) => Builder(
    builder: (context) => Scaffold(
      extendBody: true,
      body: Stack(
        children: [
          MediaQuery(
            data: MediaQuery.of(context).copyWith(
              padding: MediaQuery.of(context).padding.copyWith(
                bottom: MediaQuery.of(context).padding.bottom + 80,
              ),
            ),
            child: page,
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: NavigationPill(currentIndex: 3, onTap: (_) {}),
          ),
        ],
      ),
    ),
  );

  Future<void> expectLogoutClearsBar(
    WidgetTester tester, {
    required String role,
    required Widget shell,
  }) async {
    phone(tester);
    final api = _FakeApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => _FixedAuth(api, role)),
        ],
        child: MaterialApp(theme: ThemeData.light(), home: shell),
      ),
    );
    await frames(tester);
    // Scroll to the very end of the page.
    for (var i = 0; i < 4; i++) {
      await tester.drag(
        find.byType(SingleChildScrollView).first,
        const Offset(0, -1500),
      );
      await frames(tester, 3);
    }
    final logout = find.ancestor(
      of: find.text('LOG OUT'),
      matching: find.byType(InkWell),
    );
    final pill = find.descendant(
      of: find.byType(M4BottomNav),
      matching: find.byType(ClipRRect),
    );
    final buttonBottom = tester.getRect(logout.first).bottom;
    final barTop = tester.getRect(pill.first).top;
    expect(
      buttonBottom,
      lessThanOrEqualTo(barTop - 8),
      reason: 'LOG OUT ends at $buttonBottom, the bar starts at $barTop',
    );
    tester.takeException();
  }

  testWidgets('investor profile: LOG OUT rests above the bar', (tester) async {
    await expectLogoutClearsBar(
      tester,
      role: 'investor',
      shell: extendBodyShell(
        const InvestorProfileScreen(),
        InvestorBottomNav(currentIndex: 3, onTap: (_) {}),
      ),
    );
  });

  testWidgets('CP profile: LOG OUT rests above the bar', (tester) async {
    await expectLogoutClearsBar(
      tester,
      role: 'cp',
      shell: extendBodyShell(
        const CpProfileScreen(),
        CpBottomNav(currentIndex: 3, onTap: (_) {}),
      ),
    );
  });

  testWidgets('customer profile: LOG OUT rests above the bar', (tester) async {
    await expectLogoutClearsBar(
      tester,
      role: 'user',
      shell: customerShell(const ProfileScreen()),
    );
  });

  // ── The bar hides while scrolling down ─────────────────────────────────

  Future<NavAutoHideController> pumpHarness(
    WidgetTester tester, {
    bool accessible = false,
    Widget? page,
  }) async {
    phone(tester);
    final c = NavAutoHideController();
    addTearDown(c.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData.fromView(
            tester.view,
          ).copyWith(accessibleNavigation: accessible),
          child: Scaffold(
            extendBody: true,
            body: NavAutoHideListener(
              controller: c,
              child:
                  page ??
                  ListView(
                    children: [
                      for (var i = 0; i < 60; i++)
                        SizedBox(height: 60, child: Text('row $i')),
                    ],
                  ),
            ),
            bottomNavigationBar: NavAutoHideBar(
              controller: c,
              child: InvestorBottomNav(currentIndex: 0, onTap: (_) {}),
            ),
          ),
        ),
      ),
    );
    return c;
  }

  bool barShown(WidgetTester tester) =>
      tester.widget<AnimatedSlide>(find.byType(AnimatedSlide)).offset ==
      Offset.zero;

  testWidgets('scrolling down hides the bar; scrolling up brings it back', (
    tester,
  ) async {
    final c = await pumpHarness(tester);
    expect(barShown(tester), isTrue);

    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(c.visible, isFalse);
    expect(barShown(tester), isFalse);
    // Off the screen, and it takes no taps.
    final pill = find.descendant(
      of: find.byType(M4BottomNav),
      matching: find.byType(ClipRRect),
    );
    expect(tester.getRect(pill.first).top, greaterThanOrEqualTo(800));
    expect(
      tester
          .widget<IgnorePointer>(
            find.ancestor(
              of: find.byType(AnimatedSlide),
              matching: find.byType(IgnorePointer),
            ).first,
          )
          .ignoring,
      isTrue,
    );

    await tester.drag(find.byType(ListView), const Offset(0, 120));
    await tester.pumpAndSettle();
    expect(c.visible, isTrue);
    expect(barShown(tester), isTrue);
  });

  testWidgets('back at the top: the bar is shown', (tester) async {
    final c = await pumpHarness(tester);
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(c.visible, isFalse);
    // A programmatic jump to the top (no finger) still brings it back.
    final pos = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    pos.jumpTo(0);
    await tester.pumpAndSettle();
    expect(c.visible, isTrue);
  });

  testWidgets('sideways swipes (photo carousels) leave the bar alone', (
    tester,
  ) async {
    final c = await pumpHarness(
      tester,
      page: PageView(
        children: [for (var i = 0; i < 3; i++) Center(child: Text('p$i'))],
      ),
    );
    await tester.drag(find.byType(PageView), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(c.visible, isTrue);
  });

  testWidgets('with TalkBack on, the bar never hides', (tester) async {
    final c = await pumpHarness(tester, accessible: true);
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(c.visible, isFalse); // the page did scroll down …
    expect(barShown(tester), isTrue); // … but the bar stays
  });

  testWidgets('show() brings it back (tab change, menu closed)', (
    tester,
  ) async {
    final c = await pumpHarness(tester);
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(barShown(tester), isFalse);
    c.show();
    await tester.pumpAndSettle();
    expect(barShown(tester), isTrue);
  });

  // ── Pages pushed over the shell (PortalBottomNav) ──────────────────────

  testWidgets('Help Center (a pushed page): the bar hides and comes back', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(360, 640);
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 48);
    addTearDown(tester.view.reset);
    final api = _FakeApi();
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => _FixedAuth(api, 'investor')),
        ],
        child: MaterialApp(
          navigatorKey: nav,
          theme: ThemeData.light(),
          home: const Scaffold(),
        ),
      ),
    );
    nav.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const HelpCenterScreen()),
    );
    await frames(tester);
    expect(find.byType(InvestorBottomNav), findsOneWidget);
    expect(barShown(tester), isTrue);

    await tester.drag(
      find.byType(SingleChildScrollView).first,
      const Offset(0, -300),
    );
    await frames(tester, 3);
    expect(barShown(tester), isFalse);

    await tester.drag(
      find.byType(SingleChildScrollView).first,
      const Offset(0, 100),
    );
    await frames(tester, 3);
    expect(barShown(tester), isTrue);
    tester.takeException();
  });

  /// A page pushed over the shell that draws the bar itself (like the
  /// booking and partner pages), in an app with the root listener.
  Future<GlobalKey<NavigatorState>> pumpPushedPage(
    WidgetTester tester, {
    bool withRoot = true,
  }) async {
    phone(tester);
    final api = _FakeApi();
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => _FixedAuth(api, 'cp')),
        ],
        child: MaterialApp(
          navigatorKey: nav,
          builder: (context, child) =>
              withRoot ? NavAutoHideRoot(child: child!) : child!,
          home: const Scaffold(),
        ),
      ),
    );
    nav.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          extendBody: true,
          body: ListView(
            children: [
              for (var i = 0; i < 60; i++)
                SizedBox(height: 60, child: Text('row $i')),
            ],
          ),
          bottomNavigationBar: CpBottomNav(currentIndex: 0, onTap: (_) {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return nav;
  }

  testWidgets('a page that draws its own bar hides it too (app root)', (
    tester,
  ) async {
    await pumpPushedPage(tester);
    expect(barShown(tester), isTrue);
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(barShown(tester), isFalse);
    await tester.drag(find.byType(ListView), const Offset(0, 120));
    await tester.pumpAndSettle();
    expect(barShown(tester), isTrue);
  });

  testWidgets("scrolling a sheet over the page leaves the page's bar alone", (
    tester,
  ) async {
    final nav = await pumpPushedPage(tester);
    showModalBottomSheet<void>(
      context: nav.currentContext!,
      builder: (_) => ListView(
        children: [
          for (var i = 0; i < 40; i++)
            SizedBox(height: 60, child: Text('sheet $i')),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.text('sheet 2'), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(barShown(tester), isTrue);
  });

  testWidgets('without the app root the bar simply stays put', (tester) async {
    await pumpPushedPage(tester, withRoot: false);
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(barShown(tester), isTrue);
  });

  testWidgets('a shell bar is not wrapped twice', (tester) async {
    await pumpHarness(tester);
    expect(find.byType(NavAutoHideBar), findsOneWidget);
  });

  testWidgets('scrolling the side menu does not hide the bar', (tester) async {
    phone(tester);
    final api = _FakeApi();
    final scaffold = GlobalKey<ScaffoldState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => _FixedAuth(api, 'investor')),
        ],
        child: MaterialApp(
          home: NavAutoHideScope(
            child: Scaffold(
              key: scaffold,
              drawer: Drawer(
                child: ListView(
                  children: [
                    for (var i = 0; i < 60; i++)
                      SizedBox(height: 60, child: Text('menu $i')),
                  ],
                ),
              ),
              body: const SizedBox.expand(),
              bottomNavigationBar: const PortalBottomNav(),
            ),
          ),
        ),
      ),
    );
    scaffold.currentState!.openDrawer();
    await tester.pumpAndSettle();
    await tester.drag(find.text('menu 3'), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(barShown(tester), isTrue);
  });
}
