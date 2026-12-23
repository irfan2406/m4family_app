import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/main.dart';
import 'package:m4_mobile/presentation/providers/cp_shell_provider.dart';
import 'package:m4_mobile/presentation/providers/investor_shell_provider.dart';
import 'package:m4_mobile/presentation/widgets/guest_main_shell.dart';
import 'package:m4_mobile/presentation/widgets/main_shell.dart';

import '../support/fake_webview_platform.dart';
import 'sweep_support.dart';

/// Every side-menu button in all four portals, in the real app: opened from
/// the Home tab, from another tab and from pages laid over the tabs, each
/// button must close the menu and show its page.
///
/// Reported: the partner menu said "Dashboard" (Home everywhere else), and
/// buttons looked dead. Home / Profile / Properties / Support Hub / Enquiry
/// opened on a page over the tabs changed the tab out of sight; investors got
/// the customer menu on their Properties tab and pages (most buttons did
/// nothing, Investor Relations / Referral / Logout missing); the guest Home
/// button kept the menu open and stayed on the tab that was showing; and on
/// tabs with a menu of their own (customer Properties / Communities / Custom
/// Views, partner Properties / Tracker, investor Properties) the menu opened
/// underneath the floating bottom bar, LOG OUT hidden behind it.
class _Portal {
  const _Portal(
    this.name,
    this.role,
    this.tabs,
    this.menu,
    this.items,
    this.pages, {
    this.moreTabs = const [],
  });
  final String name;
  final String? role;
  final StateProvider<int> tabs;

  /// The menu widget this portal must show everywhere.
  final String menu;

  /// Button ("Group>Item" inside a group) → the page it must show. A leading
  /// "*" marks a button that asks "are you sure?" first.
  final Map<String, String> items;

  /// Pages laid over the tabs that have the menu too.
  final List<String> pages;

  /// More tabs to open the menu from (besides Home and the second tab).
  final List<int> moreTabs;
}

const _confirm = 'CONFIRM';

final _portals = [
  _Portal(
    'guest',
    null,
    guestNavigationProvider,
    'GuestSidebarMenu',
    {
      'Home': 'GuestDashboardScreen',
      'Community': 'CommunityListScreen',
      'Properties': 'ProjectListScreen',
      'Content Hub>Media': 'GuestContentHubScreen',
      'Content Hub>Highlights': 'GuestContentHubScreen',
      'Content Hub>Events': 'GuestContentHubScreen',
      'Content Hub>Blog': 'GuestContentHubScreen',
      'Custom Views': 'GuestCustomViewsScreen',
      'Who We Are': 'AboutScreen',
      'Connect>CP Login': 'CpLoginScreen',
      'Connect>Investor Login': 'InvestorLoginScreen',
      'Connect>Customer Login': 'LoginScreen',
      'Careers': 'CareersScreen',
      'Contact': 'ContactScreen',
      'Enquiry': 'GuestDashboardScreen',
      '*EXIT APP': _confirm,
    },
    ['/communities', '/projects', '/media'],
  ),
  _Portal(
    'customer',
    'customer',
    navigationProvider,
    'SidebarMenu',
    {
      'Home': 'DashboardScreen',
      'Communities': 'CommunityListScreen',
      'Properties': 'ProjectListScreen',
      'Content Hub>Media': 'ContentHubScreen',
      'Content Hub>Highlights': 'ContentHubScreen',
      'Content Hub>Events': 'ContentHubScreen',
      'Content Hub>Blog': 'ContentHubScreen',
      'Custom Views>My Custom Views': 'MyCustomViewsScreen',
      'Custom Views>Custom Views': 'CustomViewsScreen',
      'Notifications': 'NotificationListScreen',
      'Who we are': 'AboutScreen',
      'Contact Us': 'ContactScreen',
      'Careers': 'CareersScreen',
      'Enquiry': 'DashboardScreen',
      'About': 'AboutScreen',
      '*LOG OUT': _confirm,
    },
    ['/communities', '/media'],
    moreTabs: [4, 6], // Communities, Custom Views
  ),
  _Portal(
    'partner',
    'cp',
    cpNavigationIndexProvider,
    'CpSidebarMenu',
    {
      'Home': 'CpHomeScreen',
      'Profile': 'CpProfileScreen',
      'Notifications': 'NotificationListScreen',
      'Properties': 'ProjectListScreen',
      'Custom Views': 'GuestCustomViewsScreen',
      'Content Hub>Media': 'GuestContentHubScreen',
      'Content Hub>Highlights': 'GuestContentHubScreen',
      'Content Hub>Events': 'GuestContentHubScreen',
      'Content Hub>Blog': 'CpBlogScreen',
      'Communities': 'CommunityListScreen',
      'Bookings': 'CpMyBookingsScreen',
      'Referrals': 'CpReferralScreen',
      'Support Hub': 'SupportScreen',
      'Enquiry': 'CpInquiryScreen',
      '*LOGOUT': _confirm,
    },
    ['/communities', '/cp/blog', '/cp/booking/my-bookings', '/cp/media'],
    moreTabs: [2], // Properties (the second tab is the Tracker)
  ),
  _Portal(
    'investor',
    'investor',
    investorNavigationIndexProvider,
    'InvestorSidebarMenu',
    {
      'Home': 'InvestorHomeScreen',
      'Communities': 'CommunityListScreen',
      'Properties': 'ProjectListScreen',
      'Content Hub>Media': 'GuestContentHubScreen',
      'Content Hub>Highlights': 'GuestContentHubScreen',
      'Content Hub>Events': 'GuestContentHubScreen',
      'Content Hub>Blog': 'GuestContentHubScreen',
      'Custom Views>Custom Views': 'GuestCustomViewsScreen',
      'Custom Views>My Custom Views': 'MyCustomViewsScreen',
      'Notifications': 'NotificationListScreen',
      'Who we are': 'AboutScreen',
      'Contact Us': 'ContactScreen',
      'Careers': 'CareersScreen',
      'Investor Relations': 'InvestorRelationsScreen',
      'Enquiry': 'InvestorHomeScreen',
      'Referral': 'InvestorReferralScreen',
      '*LOGOUT': _confirm,
    },
    ['/investor/communities', '/investor/media', '/investor/about'],
  ),
];

void main() {
  for (final p in _portals) {
    testWidgets('${p.name}: every side-menu button shows its page, from '
        'any tab and from pages over the tabs', (tester) async {
      await runIgnoringFontFetch(() async {
        GoogleFonts.config.allowRuntimeFetching = false;
        await loadSweepFonts();
        installFakeWebViewPlatform();
        mockSweepPlugins();
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async => null,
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

        // The pages actually on screen in the top route.
        Set<String> onScreen() {
          final names = <String>{};
          final screen = Offset.zero & tester.view.physicalSize;
          for (final e in find.byWidgetPredicate((_) => true).evaluate()) {
            final n = e.widget.runtimeType.toString();
            if (!n.endsWith('Screen')) continue;
            if (ModalRoute.of(e)?.isCurrent != true) continue;
            final ro = e.findRenderObject();
            if (ro is! RenderBox || !ro.hasSize || !ro.attached) continue;
            final r = (ro.localToGlobal(Offset.zero) & ro.size).intersect(
              screen,
            );
            if (r.width >= 50 && r.height >= 50) names.add(n);
          }
          return names;
        }

        // Opens the menu of the page in front, like its ☰ button.
        Future<void> openMenu() async {
          ScaffoldState? front;
          for (final e in find.byType(Scaffold).evaluate()) {
            final s = (e as StatefulElement).state as ScaffoldState;
            if (s.widget.drawer == null) continue;
            if (ModalRoute.of(e)?.isCurrent != true) continue;
            final ro = e.findRenderObject();
            if (ro is RenderBox &&
                ro.hasSize &&
                ro.localToGlobal(Offset.zero).dx.abs() > 5) {
              continue; // a tab off to the side
            }
            front = s;
          }
          expect(front, isNotNull, reason: 'a menu to open');
          front!.openDrawer();
          await sweepFrames(tester, 4);
        }

        String menuShown() {
          var name = '-';
          final d = find.byType(Drawer).evaluate();
          if (d.isEmpty) return name;
          d.first.visitAncestorElements((a) {
            final n = a.widget.runtimeType.toString();
            if (n.endsWith('SidebarMenu')) {
              name = n;
              return false;
            }
            return true;
          });
          return name;
        }

        Future<void> start(String? page, int tab) async {
          for (var i = 0; i < 6; i++) {
            final nav = tester.state<NavigatorState>(
              find.byType(Navigator).first,
            );
            if (!nav.canPop()) break;
            nav.pop();
            await sweepFrames(tester, 2);
          }
          router.go('/home');
          await sweepFrames(tester, 4);
          container.read(p.tabs.notifier).state = tab;
          await sweepFrames(tester, 4);
          if (page != null) {
            router.push(page);
            await sweepFrames(tester, 6);
          }
        }

        Future<void> tapInMenu(String label) async {
          final f = find.descendant(
            of: find.byType(Drawer),
            matching: find.text(label),
          );
          if (f.evaluate().isEmpty) {
            // Lower rows are built only once scrolled to.
            await tester.scrollUntilVisible(
              f,
              150,
              scrollable: find
                  .descendant(
                    of: find.byType(Drawer),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            );
          }
          await tester.ensureVisible(f.last);
          await sweepFrames(tester, 2);
          await tester.tap(f.last);
          await sweepFrames(tester, 6);
        }

        final starts = <(String, String?, int)>[
          ('Home tab', null, 0),
          ('second tab', null, 1),
          for (final t in p.moreTabs) ('tab $t', null, t),
          for (final page in p.pages) (page, page, 1),
        ];
        for (final (from, page, tab) in starts) {
          await start(page, tab);
          await openMenu();
          expect(menuShown(), p.menu, reason: 'menu on $from');
          if (p.name == 'partner') {
            expect(
              find.descendant(
                of: find.byType(Drawer),
                matching: find.text('Dashboard'),
              ),
              findsNothing,
              reason: 'the partner menu says Home',
            );
          }

          for (final MapEntry(key: item, value: want) in p.items.entries) {
            final why = '${p.name}: "$item" from $from';
            await start(page, tab);
            await openMenu();
            for (final label in item.replaceFirst('*', '').split('>')) {
              await tapInMenu(label);
            }
            expect(tester.takeException(), isNull, reason: why);
            expect(
              find.textContaining('Page Not Found'),
              findsNothing,
              reason: why,
            );
            if (want == _confirm) {
              expect(
                find.text('Logout').evaluate().isNotEmpty ||
                    find.text('Exit App').evaluate().isNotEmpty,
                isTrue,
                reason: '$why asks first',
              );
              continue;
            }
            expect(find.byType(Drawer), findsNothing, reason: '$why closes');
            expect(onScreen(), contains(want), reason: why);
          }
        }
        await tester.pumpWidget(const SizedBox());
        await sweepFrames(tester, 30);
      });
    }, timeout: const Timeout(Duration(minutes: 20)));
  }
}
