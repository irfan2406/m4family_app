import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m4_mobile/core/network/old_android_links.dart';
import 'package:m4_mobile/core/network/trusted_roots.dart';
import 'package:m4_mobile/core/services/push_notifications.dart';
import 'package:m4_mobile/presentation/providers/amenity_catalog.dart';
import 'package:m4_mobile/presentation/widgets/photo_prewarm_scope.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/core/utils/app_toast.dart';
import 'package:m4_mobile/core/utils/toast_timing.dart';
import 'package:m4_mobile/core/utils/image_variants.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/presentation/screens/auth/login_screen.dart';
import 'package:m4_mobile/presentation/screens/auth/cp_login_screen.dart';
import 'package:m4_mobile/presentation/screens/auth/cp_signup_screen.dart';
import 'package:m4_mobile/presentation/screens/auth/cp_forgot_password_screen.dart';
import 'package:m4_mobile/presentation/screens/auth/onboarding_screen.dart';
import 'package:m4_mobile/presentation/screens/profile/profile_settings_screen.dart';
import 'package:m4_mobile/presentation/screens/profile/guest_profile_screen.dart';
import 'package:m4_mobile/presentation/screens/profile/family_members_screen.dart';
import 'package:m4_mobile/presentation/screens/profile/app_settings_screen.dart';
import 'package:m4_mobile/presentation/screens/profile/portfolio_screen.dart';
import 'package:m4_mobile/presentation/screens/support/ticket_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/search/search_screen.dart';
import 'package:m4_mobile/presentation/screens/projects/premium_upsell_screen.dart';
import 'package:m4_mobile/presentation/screens/projects/premium_checkout_screen.dart';
import 'package:m4_mobile/presentation/screens/profile/referral_screen.dart';
import 'package:m4_mobile/presentation/screens/support/schedule_visit_screen.dart';
import 'package:m4_mobile/presentation/screens/support/support_logs_screen.dart';
import 'package:m4_mobile/presentation/screens/support/support_screen.dart';
import 'package:m4_mobile/presentation/screens/support/help_center_screen.dart';
import 'package:m4_mobile/presentation/screens/support/create_ticket_screen.dart';
import 'package:m4_mobile/presentation/screens/support/contact_support_screen.dart';
import 'package:m4_mobile/presentation/screens/profile/my_property_screen.dart';
import 'package:m4_mobile/presentation/screens/profile/legal_vault_screen.dart';
import 'package:m4_mobile/presentation/screens/profile/deactivate_account_screen.dart';
import 'package:m4_mobile/presentation/widgets/main_shell.dart';
import 'package:m4_mobile/presentation/widgets/guest_main_shell.dart';
import 'package:m4_mobile/presentation/widgets/cp_main_shell.dart';
import 'package:m4_mobile/presentation/widgets/investor_main_shell.dart';
import 'package:m4_mobile/presentation/providers/investor_shell_provider.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_login_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_portfolio_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_payments_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_payment_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_installments_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_tax_reports_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_tax_report_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_documents_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_document_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_project_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_elite_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_elite_cp_connect_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_elite_investor_connect_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_referral_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_referral_active_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_referral_closed_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_cp_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_settings_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_security_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_change_password_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_set_password_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_profile_details_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_profile_change_password_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_delete_account_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_purge_cache_screen.dart';
import 'package:m4_mobile/presentation/screens/notifications/notification_list_screen.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/about/about_screen.dart';
import 'package:m4_mobile/presentation/screens/communities/community_list_screen.dart';
import 'package:m4_mobile/presentation/screens/projects/project_list_screen.dart';
import 'package:m4_mobile/presentation/screens/careers/careers_screen.dart';
import 'package:m4_mobile/presentation/screens/communities/community_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/communities/community_projects_screen.dart';
import 'package:m4_mobile/presentation/screens/pages/page_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/projects/guest_project_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/custom_views/custom_views_screen.dart';
import 'package:m4_mobile/presentation/screens/custom_views/guest_custom_views_screen.dart';
import 'package:m4_mobile/presentation/screens/support/contact_screen.dart';
import 'package:m4_mobile/presentation/screens/content_hub/content_hub_screen.dart';
import 'package:m4_mobile/core/utils/cp_home_redirect.dart';
import 'package:m4_mobile/core/utils/schedule_visit_route.dart';
import 'package:m4_mobile/presentation/widgets/session_expired_scope.dart';
import 'package:m4_mobile/presentation/widgets/home_tab_on_sign_in_scope.dart';
import 'package:m4_mobile/presentation/widgets/keyboard_dismiss_scope.dart';
import 'package:m4_mobile/presentation/screens/profile/referral_redeem_screen.dart';
import 'package:m4_mobile/presentation/screens/profile/points_history_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_referral_redeem_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_payment_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_elite_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_residential_connect_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_security_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_change_password_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_tax_report_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_profile_details_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_delete_account_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_employees_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_purge_cache_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_referral_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_payments_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_tracker_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_hub_calculator_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_hub_analytics_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_hub_network_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_updates_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_hub_reports_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_hub_insights_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_my_bookings_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_site_visit_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_inquiry_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_profile_settings_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_elite_cp_connect_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_elite_investor_connect_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_tax_reports_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_visits_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_hub_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_project_detail_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_blog_screen.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_shell_entry_screen.dart';
import 'package:m4_mobile/presentation/screens/selection_logs/selection_logs_screen.dart';
import 'package:m4_mobile/presentation/screens/custom_views/my_custom_views_screen.dart';
import 'package:m4_mobile/presentation/widgets/navigation_pill.dart';
import 'package:m4_mobile/presentation/widgets/live_sync_scope.dart';
import 'package:m4_mobile/presentation/widgets/push_notifications_scope.dart';
import 'package:m4_mobile/presentation/widgets/nav_auto_hide.dart';
import 'package:m4_mobile/presentation/widgets/tablet_frame.dart';
import 'package:flutter_animate/flutter_animate.dart';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter/rendering.dart';

void main() async {
  debugPaintSizeEnabled = false;
  debugPaintBaselinesEnabled = false;
  debugPaintPointersEnabled = false;
  debugPaintLayerBordersEnabled = false;
  debugRepaintRainbowEnabled = false;

  WidgetsFlutterBinding.ensureInitialized();

  // Before any request: Android 7.0 does not trust our servers' certificates
  // on its own (no properties, pictures or sign-in there without this).
  TrustedRoots.install();
  // Same phones: their browser refuses our servers, so links to them (e.g. a
  // brochure) stay inside the app there.
  unawaited(OldAndroidLinks.install());

  // Image cache budget: the backend serves large photos, so the 100MB default
  // evicts decoded images quickly and they re-decode on every scroll/revisit —
  // which reads as slow image loading. A larger budget keeps recently seen
  // images hot so they reappear instantly. (The gallery prefetcher still
  // raises this further while a full-screen gallery is open.)
  PaintingBinding.instance.imageCache.maximumSizeBytes = 200 << 20; // 200 MB

  // Edge-to-edge: the app paints behind the status bar and the gesture bar,
  // so every portal fills the whole screen instead of sitting inside two
  // system-coloured strips. SafeArea still keeps controls out of those areas.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      // Phones with the three buttons (‹ ○ |||): Android lays a see-through
      // dark strip behind them, so the page no longer runs straight under
      // the buttons and they stay easy to see on any page. The gesture line
      // gets no strip. (Android 10 and newer; older phones never draw the
      // page behind their buttons.)
      systemNavigationBarContrastEnforced: true,
    ),
  );

  // .env MUST stay awaited: OnboardingScreen.initState reads authProvider,
  // whose ApiClient calls dotenv.get() — loading it lazily would throw. It is
  // a small bundled asset (~ms), so it is not what delayed the splash.
  // The small-picture list from the last launch loads alongside it (a few KB):
  // the homes draw their saved catalog in the first frames, and without it
  // those frames would start downloading the multi-MB originals.
  await Future.wait([
    dotenv.load(fileName: ".env"),
    loadSavedImageVariants().timeout(
      const Duration(milliseconds: 400),
      onTimeout: () {},
    ),
  ]);

  // Firebase (push notifications) starts in the background — not awaited, so
  // it never delays the first frame.
  unawaited(PushNotifications.start());

  // No theme preference to read: the app is light-only, so nothing has to be
  // restored from storage before the first frame.
  runApp(const ProviderScope(child: M4FamilyApp()));
}

class M4FamilyApp extends ConsumerWidget {
  const M4FamilyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Light only. No darkTheme and no themeMode state: the app never follows
    // the device appearance, so a phone set to dark still gets M4 light.
    // (The deep-green showcase surfaces are NOT dark mode — screens opt into
    // M4Theme.darkTheme locally; see the shells.)
    return MaterialApp.router(
      title: 'M4 Family',
      debugShowCheckedModeBanner: false,
      theme: M4Theme.lightTheme,
      themeMode: ThemeMode.light,
      themeAnimationDuration: Duration.zero,
      routerConfig: _router,
      // Draw text at the size the screens were designed for, whatever the
      // phone's own font-size setting says.
      //
      // Every layout here is built from fixed-width rows, chips and cards
      // measured at a 1.0 text scale. On a handset whose system font is
      // turned up — Realme UI's Font Size slider, Samsung's Display size,
      // Android's Settings > Display > Font size — the same strings render
      // wider and taller and push straight past those bounds: 'N MILESTONES'
      // out of its chip, a support card's title onto a second line, the AM/PM
      // column out of the date wheel. In a debug build that shows as the
      // yellow-and-black overflow stripes reported from a Realme GT 60;
      // in release the text is silently clipped instead. Reproduced here at
      // 1.5x and gone at 1.0x.
      //
      // Clamping in one place covers every screen, including any added later.
      builder: (context, child) {
        final media = MediaQuery.of(context);
        // Honour the phone's font-size setting, capped at 1.5x. Every screen
        // is verified overflow-free up to that on 320dp and 360dp screens;
        // past it the fixed-height cards in this design cannot hold their
        // text. The floor is 1.0 so the layout never renders smaller than it
        // was drawn. The floor follows Android's own smallest setting rather
        // than 1.0, so a phone set to small text actually gets it.
        final scale = media.textScaler.scale(1).clamp(0.85, 1.5);
        // Every toast (SnackBar) in the app goes through this messenger, so
        // each one is on screen for 1.5 s and then goes away by itself (see
        // toast_timing.dart). It holds the root messenger key, and sits above
        // the scopes below so their messages go through it too.
        return M4ScaffoldMessenger(
          key: rootScaffoldMessengerKey,
          child: MediaQuery(
            data: media.copyWith(textScaler: TextScaler.linear(scale)),
            // Keeps admin edits flowing in while the app is open (see
            // LiveSyncScope): projects, config, content and communities.
            child: LiveSyncScope(
              // Amenity catalogue + icons, loaded once at start so every
              // project's Amenities grid shows its real icons immediately.
              child: AmenityCatalogScope(
                // Project photos downloaded from app start, so property
                // cards show them at once instead of after 5–15 s.
                child: PhotoPrewarmScope(
                  // Phone pop-ups: registers this phone after sign-in and
                  // opens the right page when one is tapped.
                  child: PushNotificationsScope(
                    router: _router,
                    // The floating bottom bar hides while its page scrolls
                    // down, on every page that shows it.
                    child: NavAutoHideRoot(
                      // A session the server ends while the app is open (401)
                      // lands on that portal's login page.
                      child: SessionExpiredScope(
                        router: _router,
                        // After signing out and in again, every portal opens
                        // on its Home tab (see HomeTabOnSignInScope).
                        child: HomeTabOnSignInScope(
                          // A tap outside the field being typed in hides the
                          // keyboard, on every page (see KeyboardDismissScope).
                          child: KeyboardDismissScope(
                            // Tablets and iPads: a phone-width column in the
                            // middle of the screen (phones unchanged).
                            child: TabletFrame(
                              child: child ?? const SizedBox.shrink(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// Basic router configuration
final GoRouter _router = GoRouter(
  initialLocation: '/onboarding',
  routes: [
    GoRoute(
      path: '/onboarding',
      builder: (context, state) => const OnboardingScreen(),
    ),
    GoRoute(
      path: '/login',
      builder: (context, state) {
        final step =
            int.tryParse(state.uri.queryParameters['step'] ?? '0') ?? 0;
        final role = state.uri.queryParameters['role'] ?? 'CUSTOMER';
        return LoginScreen(initialStep: step, initialRole: role);
      },
    ),
    GoRoute(
      path: '/auth/cp/login',
      builder: (context, state) => const CpLoginScreen(),
    ),
    GoRoute(
      path: '/auth/cp/signup',
      builder: (context, state) => const CpSignupScreen(),
    ),
    GoRoute(
      path: '/auth/cp/forgot-password',
      builder: (context, state) => const CpForgotPasswordScreen(),
    ),
    GoRoute(path: '/', builder: (context, state) => const SplashScreen()),
    GoRoute(
      path: '/home',
      builder: (context, state) => const ConditionalHomeShell(),
    ),
    GoRoute(
      path: '/cp/dashboard',
      // The old landing page: the partner Home tab instead.
      redirect: cpHomeRedirect,
    ),
    GoRoute(
      path: '/cp/referral',
      builder: (context, state) => const CpReferralScreen(),
    ),
    GoRoute(
      path: '/cp/payments',
      builder: (context, state) => const CpPaymentsScreen(),
    ),
    GoRoute(
      path: '/cp/tracker',
      builder: (context, state) => const CpTrackerScreen(),
    ),
    GoRoute(
      path: '/cp/hub/analytics',
      builder: (context, state) => const CpHubAnalyticsScreen(),
    ),
    GoRoute(
      path: '/cp/hub/calculator',
      builder: (context, state) => const CpHubCalculatorScreen(),
    ),
    GoRoute(
      path: '/cp/hub/network',
      builder: (context, state) => const CpHubNetworkScreen(),
    ),
    GoRoute(
      path: '/cp/hub/reports',
      builder: (context, state) => const CpHubReportsScreen(),
    ),
    GoRoute(
      path: '/cp/hub/insights',
      builder: (context, state) => const CpHubInsightsScreen(),
    ),
    GoRoute(
      path: '/cp/booking/my-bookings',
      builder: (context, state) => const CpMyBookingsScreen(),
    ),
    GoRoute(
      path: '/cp/booking/site-visit',
      builder: (context, state) => const CpSiteVisitScreen(),
    ),
    GoRoute(
      path: '/cp/booking/schedule-visit',
      builder: (context, state) => const CpSiteVisitScreen(),
    ),
    GoRoute(
      path: '/cp/booking/inquiry',
      builder: (context, state) => const CpInquiryScreen(),
    ),
    GoRoute(
      path: '/cp/settings',
      builder: (context, state) => const CpProfileSettingsScreen(),
    ),
    GoRoute(
      path: '/cp/profile/settings',
      builder: (context, state) => const CpProfileSettingsScreen(),
    ),
    GoRoute(
      path: '/cp/profile/ticket-logs',
      builder: (context, state) => const SupportLogsScreen(),
    ),
    GoRoute(
      path: '/cp/elite/cp-connect',
      builder: (context, state) => const CpEliteCpConnectScreen(),
    ),
    GoRoute(
      path: '/cp/elite/investor-connect',
      builder: (context, state) => const CpEliteInvestorConnectScreen(),
    ),
    GoRoute(
      path: '/cp/elite',
      builder: (context, state) => const CpEliteScreen(),
    ),
    GoRoute(
      path: '/cp/elite/residential-connect',
      builder: (context, state) => const CpResidentialConnectScreen(),
    ),
    GoRoute(
      path: '/cp/referral/redeem',
      builder: (context, state) => const CpReferralRedeemScreen(),
    ),
    GoRoute(
      path: '/cp/payments/:id',
      builder: (context, state) => CpPaymentDetailScreen(
        commissionId: state.pathParameters['id']!,
        initialData: state.extra as Map<String, dynamic>?,
      ),
    ),
    // --- CP breadth (reuse existing screens + new CP profile/security screens) ---
    GoRoute(
      path: '/cp/notifications',
      builder: (context, state) => const NotificationListScreen(),
    ),
    GoRoute(
      path: '/cp/communities',
      builder: (context, state) => const CommunityListScreen(),
    ),
    GoRoute(
      path: '/cp/communities/:slug',
      builder: (context, state) => CommunityDetailScreen(
        community: state.extra ?? {'_id': state.pathParameters['slug']!},
      ),
    ),
    GoRoute(
      path: '/cp/communities/:slug/projects',
      builder: (context, state) =>
          CommunityProjectsListScreen(slug: state.pathParameters['slug']!),
    ),
    GoRoute(
      path: '/cp/events',
      builder: (context, state) => const GuestContentHubScreen(
        title: 'M4 EVENTS',
        subtitle: 'Stay updated with our latest upcoming events.',
        typeIcon: LucideIcons.calendar,
        emptyMessage: 'No event posts found',
        contentType: 'event',
      ),
    ),
    GoRoute(
      path: '/cp/highlights',
      builder: (context, state) => const GuestContentHubScreen(
        title: 'PROPERTY\nHIGHLIGHTS',
        subtitle: 'Stay updated with our latest achievements and milestones.',
        typeIcon: LucideIcons.zap,
        emptyMessage: 'No highlights posts found',
        contentType: 'highlight',
      ),
    ),
    GoRoute(
      path: '/cp/media',
      builder: (context, state) => const GuestContentHubScreen(
        title: 'MEDIA\nGALLERY',
        subtitle: 'Stay updated with our latest multimedia releases.',
        typeIcon: LucideIcons.play,
        emptyMessage: 'No media posts found',
        contentType: 'media',
      ),
    ),
    GoRoute(
      path: '/cp/support/help-center',
      builder: (context, state) => const HelpCenterScreen(),
    ),
    GoRoute(
      path: '/cp/help',
      builder: (context, state) => const HelpCenterScreen(),
    ),
    GoRoute(
      path: '/cp/support/tickets',
      builder: (context, state) => const SupportLogsScreen(),
    ),
    GoRoute(
      path: '/cp/support/tickets/:id',
      builder: (context, state) => TicketDetailScreen(
        ticketId: state.pathParameters['id']!,
        initialTicket: state.extra as Map<String, dynamic>?,
      ),
    ),
    GoRoute(
      path: '/cp/support/new-ticket',
      builder: (context, state) => const CreateTicketScreen(),
    ),
    GoRoute(
      path: '/cp/support/logs',
      builder: (context, state) => const SupportLogsScreen(),
    ),
    GoRoute(
      path: '/cp/documents',
      builder: (context, state) => const LegalVaultScreen(),
    ),
    GoRoute(
      path: '/cp/documents/:id',
      builder: (context, state) => const LegalVaultScreen(),
    ),
    GoRoute(
      path: '/cp/customization',
      builder: (context, state) => const MyCustomViewsScreen(),
    ),
    GoRoute(
      path: '/cp/customization/detail',
      builder: (context, state) => const MyCustomViewsScreen(),
    ),
    GoRoute(
      // Web parity: CP custom-views renders the "Interactive Living /
      // Design Your Destiny" showcase (CustomViewsContent treats portal="cp"
      // as isGuest), not the personalisation-suite portfolio.
      path: '/cp/custom-views',
      builder: (context, state) => const GuestCustomViewsScreen(),
    ),
    GoRoute(
      path: '/cp/search',
      builder: (context, state) => const SearchScreen(),
    ),
    GoRoute(
      path: '/cp/about',
      builder: (context, state) => const AboutScreen(),
    ),
    GoRoute(
      path: '/cp/careers',
      builder: (context, state) => const CareersScreen(),
    ),
    GoRoute(
      path: '/cp/privacy-policy',
      builder: (context, state) =>
          const PageDetailScreen(slug: 'privacy-policy'),
    ),
    GoRoute(
      path: '/cp/projects/premium-upsell',
      builder: (context, state) => const PremiumUpsellScreen(),
    ),
    GoRoute(
      path: '/cp/projects/premium-upsell/checkout',
      builder: (context, state) => const PremiumCheckoutScreen(),
    ),
    GoRoute(
      path: '/cp/profile/app-settings',
      builder: (context, state) => const AppSettingsScreen(),
    ),
    GoRoute(
      path: '/cp/profile/portfolio',
      builder: (context, state) => const PortfolioScreen(),
    ),
    GoRoute(
      path: '/cp/security',
      builder: (context, state) => const CpSecurityScreen(),
    ),
    GoRoute(
      path: '/cp/change-password',
      builder: (context, state) => const CpChangePasswordScreen(),
    ),
    GoRoute(
      path: '/cp/tax-reports/:id',
      builder: (context, state) => CpTaxReportDetailScreen(
        reportId: state.pathParameters['id']!,
        initialData: state.extra as Map<String, dynamic>?,
      ),
    ),
    GoRoute(
      path: '/cp/profile/details',
      builder: (context, state) => const CpProfileDetailsScreen(),
    ),
    GoRoute(
      path: '/cp/profile/delete-account',
      builder: (context, state) => const CpDeleteAccountScreen(),
    ),
    GoRoute(
      path: '/cp/profile/employees',
      builder: (context, state) => const CpEmployeesScreen(),
    ),
    GoRoute(
      path: '/cp/profile/purge-cache',
      builder: (context, state) => const CpPurgeCacheScreen(),
    ),
    // --- Investor portal ---
    GoRoute(
      path: '/investor/login',
      builder: (context, state) => const InvestorLoginScreen(),
    ),
    GoRoute(
      path: '/investor/home',
      builder: (context, state) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => ProviderScope.containerOf(
            context,
          ).read(investorNavigationIndexProvider.notifier).state = 0,
        );
        return const InvestorMainShell();
      },
    ),
    GoRoute(
      path: '/investor/projects',
      builder: (context, state) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => ProviderScope.containerOf(
            context,
          ).read(investorNavigationIndexProvider.notifier).state = 1,
        );
        return const InvestorMainShell();
      },
    ),
    GoRoute(
      path: '/investor/support',
      builder: (context, state) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => ProviderScope.containerOf(
            context,
          ).read(investorNavigationIndexProvider.notifier).state = 2,
        );
        return const InvestorMainShell();
      },
    ),
    GoRoute(
      path: '/investor/profile',
      builder: (context, state) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => ProviderScope.containerOf(
            context,
          ).read(investorNavigationIndexProvider.notifier).state = 3,
        );
        return const InvestorMainShell();
      },
    ),
    // Investor money / portfolio (new investor-specific screens)
    GoRoute(
      path: '/investor/portfolio',
      builder: (context, state) => const InvestorPortfolioScreen(),
    ),
    GoRoute(
      path: '/investor/profile/portfolio',
      builder: (context, state) => const InvestorPortfolioScreen(),
    ),
    GoRoute(
      path: '/investor/payments',
      builder: (context, state) => const InvestorPaymentsScreen(),
    ),
    GoRoute(
      path: '/investor/payments/:id',
      builder: (context, state) => InvestorPaymentDetailScreen(
        paymentId: state.pathParameters['id']!,
        initialData: state.extra as Map<String, dynamic>?,
      ),
    ),
    GoRoute(
      path: '/investor/installments',
      builder: (context, state) => const InvestorInstallmentsScreen(),
    ),
    GoRoute(
      path: '/investor/tax-reports',
      builder: (context, state) => const InvestorTaxReportsScreen(),
    ),
    GoRoute(
      path: '/investor/tax-reports/:id',
      builder: (context, state) => InvestorTaxReportDetailScreen(
        reportId: state.pathParameters['id']!,
        initialData: state.extra as Map<String, dynamic>?,
      ),
    ),
    GoRoute(
      path: '/investor/documents',
      builder: (context, state) => const InvestorDocumentsScreen(),
    ),
    GoRoute(
      path: '/investor/documents/:id',
      builder: (context, state) =>
          InvestorDocumentDetailScreen(documentId: state.pathParameters['id']!),
    ),
    // Investor projects — premium-upsell BEFORE :id so it isn't captured as a param
    GoRoute(
      path: '/investor/projects/premium-upsell',
      builder: (context, state) => const PremiumUpsellScreen(),
    ),
    GoRoute(
      path: '/investor/projects/premium-upsell/checkout',
      builder: (context, state) => const PremiumCheckoutScreen(),
    ),
    GoRoute(
      path: '/investor/projects/:id',
      // Callers push the project they already have as `extra`; forward it so the
      // page renders instantly and still works when the id is a placeholder slug.
      builder: (context, state) => InvestorProjectDetailScreen(
        projectId: state.pathParameters['id']!,
        projectData: state.extra is Map
            ? Map<String, dynamic>.from(state.extra as Map)
            : null,
      ),
    ),
    GoRoute(
      path: '/investor/projects/:id/3d-view',
      builder: (context, state) => InvestorProjectDetailScreen(
        projectId: state.pathParameters['id']!,
        projectData: state.extra is Map
            ? Map<String, dynamic>.from(state.extra as Map)
            : null,
      ),
    ),
    // Investor elite
    GoRoute(
      path: '/investor/elite',
      builder: (context, state) => const InvestorEliteScreen(),
    ),
    GoRoute(
      path: '/investor/elite/cp-connect',
      builder: (context, state) => const InvestorEliteCpConnectScreen(),
    ),
    GoRoute(
      path: '/investor/elite/investor-connect',
      builder: (context, state) => const InvestorEliteInvestorConnectScreen(),
    ),
    GoRoute(
      path: '/investor/elite/residential-connect',
      builder: (context, state) => const CpResidentialConnectScreen(),
    ),
    // Investor referral
    GoRoute(
      path: '/investor/referral',
      builder: (context, state) => const InvestorReferralScreen(),
    ),
    GoRoute(
      path: '/investor/referral/active',
      builder: (context, state) => const InvestorReferralActiveScreen(),
    ),
    // TOTAL / BOOKED / REWARDED on the Referral & Rewards summary strip.
    GoRoute(
      path: '/investor/referral/all',
      builder: (context, state) =>
          const InvestorReferralActiveScreen(view: InvestorReferralView.all),
    ),
    GoRoute(
      path: '/investor/referral/booked',
      builder: (context, state) =>
          const InvestorReferralActiveScreen(view: InvestorReferralView.booked),
    ),
    GoRoute(
      path: '/investor/referral/rewarded',
      builder: (context, state) => const InvestorReferralActiveScreen(
        view: InvestorReferralView.rewarded,
      ),
    ),
    GoRoute(
      path: '/investor/referral/closed',
      builder: (context, state) => const InvestorReferralClosedScreen(),
    ),
    GoRoute(
      // The investor rewards screen pushed this before the route existed, which
      // threw "no routes for location". It reuses the shared redeem screen; the
      // caller passes the point balance as `extra`.
      path: '/investor/referral/redeem',
      builder: (context, state) => ReferralRedeemScreen(
        walletBalance: state.extra is num ? (state.extra as num).toDouble() : 0,
      ),
    ),
    GoRoute(
      // Every points line (SEE ALL on the Referral page, or a points /
      // redemption notification).
      path: PointsHistoryScreen.investorPath,
      builder: (context, state) => const PointsHistoryScreen(investor: true),
    ),
    // Investor settings / security / profile subroutes
    GoRoute(
      path: '/investor/cp',
      builder: (context, state) => const InvestorCpScreen(),
    ),
    GoRoute(
      path: '/investor/settings',
      builder: (context, state) => const InvestorSettingsScreen(),
    ),
    GoRoute(
      path: '/investor/security',
      builder: (context, state) => const InvestorSecurityScreen(),
    ),
    GoRoute(
      path: '/investor/change-password',
      builder: (context, state) => const InvestorChangePasswordScreen(),
    ),
    GoRoute(
      // Forced first-login password set (investor temporary-key flow).
      path: '/investor/set-password',
      builder: (context, state) => const InvestorSetPasswordScreen(),
    ),
    GoRoute(
      path: '/investor/profile/details',
      builder: (context, state) => const InvestorProfileDetailsScreen(),
    ),
    GoRoute(
      path: '/investor/profile/change-password',
      builder: (context, state) => const InvestorProfileChangePasswordScreen(),
    ),
    GoRoute(
      path: '/investor/profile/delete-account',
      builder: (context, state) => const InvestorDeleteAccountScreen(),
    ),
    GoRoute(
      path: '/investor/profile/purge-cache',
      builder: (context, state) => const InvestorPurgeCacheScreen(),
    ),
    GoRoute(
      path: '/investor/profile/family',
      builder: (context, state) => const FamilyMembersScreen(),
    ),
    GoRoute(
      path: '/investor/profile/app-settings',
      builder: (context, state) => const AppSettingsScreen(),
    ),
    GoRoute(
      path: '/investor/profile/ticket-logs',
      builder: (context, state) => const SupportLogsScreen(),
    ),
    GoRoute(
      path: '/investor/profile/ticket-logs/new',
      builder: (context, state) => const CreateTicketScreen(),
    ),
    // Investor reuse routes (existing screens)
    GoRoute(
      path: '/investor/communities',
      builder: (context, state) => const CommunityListScreen(),
    ),
    GoRoute(
      path: '/investor/communities/:slug',
      builder: (context, state) => CommunityDetailScreen(
        community: state.extra ?? {'_id': state.pathParameters['slug']!},
      ),
    ),
    GoRoute(
      path: '/investor/communities/:slug/projects',
      builder: (context, state) =>
          CommunityProjectsListScreen(slug: state.pathParameters['slug']!),
    ),
    GoRoute(
      path: '/investor/notifications',
      builder: (context, state) => const NotificationListScreen(),
    ),
    GoRoute(
      path: '/investor/search',
      builder: (context, state) => const SearchScreen(),
    ),
    GoRoute(
      // Web parity: "Custom Views" is the Interactive Living / Design Your
      // Destiny showcase; "My Custom Views" is the personal Portfolio Suite.
      path: '/investor/custom-views',
      builder: (context, state) => const GuestCustomViewsScreen(),
    ),
    GoRoute(
      path: '/investor/my-custom-views',
      builder: (context, state) => const MyCustomViewsScreen(),
    ),
    GoRoute(
      path: '/investor/about',
      builder: (context, state) => const AboutScreen(),
    ),
    GoRoute(
      path: '/investor/careers',
      builder: (context, state) => const CareersScreen(),
    ),
    GoRoute(
      path: '/investor/contact',
      builder: (context, state) => const ContactScreen(),
    ),
    GoRoute(
      path: '/investor/privacy-policy',
      builder: (context, state) =>
          const PageDetailScreen(slug: 'privacy-policy'),
    ),
    GoRoute(
      path: '/investor/help',
      builder: (context, state) => const HelpCenterScreen(),
    ),
    GoRoute(
      path: '/investor/events',
      builder: (context, state) => const GuestContentHubScreen(
        title: 'M4 EVENTS',
        subtitle: 'Stay updated with our latest upcoming events.',
        typeIcon: LucideIcons.calendar,
        emptyMessage: 'No event posts found',
        contentType: 'event',
      ),
    ),
    GoRoute(
      path: '/investor/highlights',
      builder: (context, state) => const GuestContentHubScreen(
        title: 'PROPERTY\nHIGHLIGHTS',
        subtitle: 'Stay updated with our latest achievements and milestones.',
        typeIcon: LucideIcons.zap,
        emptyMessage: 'No highlights posts found',
        contentType: 'highlight',
      ),
    ),
    GoRoute(
      path: '/investor/media',
      builder: (context, state) => const GuestContentHubScreen(
        title: 'MEDIA\nGALLERY',
        subtitle: 'Stay updated with our latest multimedia releases.',
        typeIcon: LucideIcons.play,
        emptyMessage: 'No media posts found',
        contentType: 'media',
      ),
    ),
    GoRoute(
      path: '/investor/blog',
      builder: (context, state) => const GuestContentHubScreen(
        title: 'M4 BLOG',
        subtitle: 'Stay updated with our latest insights and news.',
        typeIcon: LucideIcons.fileText,
        emptyMessage: 'No blog posts found',
        contentType: 'blog',
      ),
    ),
    GoRoute(
      path: '/investor/support/help-center',
      builder: (context, state) => const HelpCenterScreen(),
    ),
    GoRoute(
      path: '/investor/support/logs',
      builder: (context, state) => const SupportLogsScreen(),
    ),
    GoRoute(
      path: '/investor/support/new-ticket',
      builder: (context, state) => const CreateTicketScreen(),
    ),
    GoRoute(
      path: '/investor/support/tickets',
      builder: (context, state) => const SupportLogsScreen(),
    ),
    GoRoute(
      path: '/investor/support/tickets/:id',
      builder: (context, state) => TicketDetailScreen(
        ticketId: state.pathParameters['id']!,
        initialTicket: state.extra as Map<String, dynamic>?,
      ),
    ),
    GoRoute(
      path: '/investor/booking/my-bookings',
      builder: (context, state) => const MyPropertyScreen(isInvestor: true),
    ),
    GoRoute(
      path: '/cp/tax-reports',
      builder: (context, state) => const CpTaxReportsScreen(),
    ),
    GoRoute(path: '/cp/hub', builder: (context, state) => const CpHubScreen()),
    GoRoute(
      path: '/cp/updates',
      builder: (context, state) => const CpUpdatesScreen(),
    ),
    GoRoute(
      path: '/cp/visits',
      builder: (context, state) => CpVisitsScreen(
        initialTab: state.uri.queryParameters['tab'] == 'payments'
            ? 'payments'
            : 'visits',
        bookingId: state.uri.queryParameters['bookingId'],
      ),
    ),
    GoRoute(
      path: '/cp/blog',
      builder: (context, state) => const CpBlogScreen(),
    ),
    GoRoute(
      path: '/cp/contact',
      builder: (context, state) => const ContactScreen(),
    ),
    GoRoute(
      path: '/cp/support',
      builder: (context, state) => const CpShellEntryScreen(index: 4),
    ),
    GoRoute(
      path: '/cp/projects',
      builder: (context, state) => const CpShellEntryScreen(index: 3),
    ),
    GoRoute(
      path: '/cp/projects/:id',
      builder: (context, state) => CpProjectDetailScreen(
        projectId: state.pathParameters['id']!,
        projectData: state.extra as Map<String, dynamic>?,
      ),
    ),
    GoRoute(
      path: '/profile/settings',
      builder: (context, state) => const ProfileSettingsScreen(),
    ),
    GoRoute(
      path: '/guest/profile',
      builder: (context, state) => const GuestProfileScreen(),
    ),
    GoRoute(
      path: '/profile/family',
      builder: (context, state) => const FamilyMembersScreen(),
    ),
    GoRoute(
      path: '/profile/app-settings',
      builder: (context, state) => const AppSettingsScreen(),
    ),
    GoRoute(
      path: '/profile/portfolio',
      builder: (context, state) => const PortfolioScreen(),
    ),
    GoRoute(
      path: '/support/tickets/:id',
      builder: (context, state) => TicketDetailScreen(
        ticketId: state.pathParameters['id']!,
        initialTicket: state.extra as Map<String, dynamic>?,
      ),
    ),
    GoRoute(path: '/search', builder: (context, state) => const SearchScreen()),
    GoRoute(
      path: '/projects/premium-upsell',
      builder: (context, state) => const PremiumUpsellScreen(),
    ),
    GoRoute(
      path: '/projects/premium-checkout',
      builder: (context, state) => const PremiumCheckoutScreen(),
    ),
    GoRoute(
      path: '/profile/referral',
      builder: (context, state) => ReferralScreen(
        initialFilter: state.uri.queryParameters['filter'],
      ),
    ),
    // TOTAL / BOOKED / REWARDED on the customer Referral summary strip.
    GoRoute(
      path: '/profile/referral/all',
      builder: (context, state) => const InvestorReferralActiveScreen(
        view: InvestorReferralView.all,
        customer: true,
      ),
    ),
    GoRoute(
      path: '/profile/referral/booked',
      builder: (context, state) => const InvestorReferralActiveScreen(
        view: InvestorReferralView.booked,
        customer: true,
      ),
    ),
    GoRoute(
      path: '/profile/referral/rewarded',
      builder: (context, state) => const InvestorReferralActiveScreen(
        view: InvestorReferralView.rewarded,
        customer: true,
      ),
    ),
    GoRoute(
      // Every points line (SEE ALL on the Referral page, or a points /
      // redemption notification).
      path: PointsHistoryScreen.customerPath,
      builder: (context, state) => const PointsHistoryScreen(investor: false),
    ),
    GoRoute(
      // The website's address for a customer's closed referrals (sent as the
      // "Your referral has booked" push link): the Referral page on CLOSED.
      path: '/referral/closed',
      redirect: (context, state) => '/profile/referral?filter=closed',
    ),
    GoRoute(
      path: '/my-custom-views',
      builder: (context, state) => const MyCustomViewsScreen(),
    ),
    GoRoute(
      path: '/profile/custom-requests',
      builder: (context, state) => const SelectionLogsScreen(),
    ),
    GoRoute(
      path: '/support/schedule-visit',
      // A partner gets the Book Visit form (POST /api/cp/visits) instead.
      redirect: scheduleVisitRedirect,
      builder: (context, state) => const ScheduleVisitScreen(),
    ),
    GoRoute(
      path: '/support/logs',
      builder: (context, state) => const SupportLogsScreen(),
    ),
    GoRoute(
      path: '/support/documents',
      builder: (context, state) => const LegalVaultScreen(),
    ),
    GoRoute(
      path: '/profile/my-property',
      builder: (context, state) => const MyPropertyScreen(),
    ),
    GoRoute(
      path: '/profile/legal-vault',
      builder: (context, state) => const LegalVaultScreen(),
    ),
    GoRoute(
      path: '/profile/deactivate',
      builder: (context, state) => const DeactivateAccountScreen(),
    ),
    GoRoute(
      path: '/support',
      builder: (context, state) => const SupportScreen(showBack: true),
    ),
    GoRoute(
      path: '/support/contact',
      builder: (context, state) => const ContactScreen(),
    ),
    GoRoute(
      path: '/notifications',
      builder: (context, state) => const NotificationListScreen(),
    ),
    GoRoute(
      path: '/media',
      builder: (context, state) => const GuestContentHubScreen(
        title: 'MEDIA\nGALLERY',
        subtitle: 'Stay updated with our latest multimedia releases.',
        typeIcon: LucideIcons.play,
        emptyMessage: 'No media posts found',
        contentType: 'media',
      ),
    ),
    GoRoute(
      path: '/highlights',
      builder: (context, state) => const GuestContentHubScreen(
        title: 'PROPERTY\nHIGHLIGHTS',
        subtitle: 'Stay updated with our latest achievements and milestones.',
        typeIcon: LucideIcons.zap,
        emptyMessage: 'No highlights posts found',
        contentType: 'highlight',
      ),
    ),
    GoRoute(
      path: '/events',
      builder: (context, state) => const GuestContentHubScreen(
        title: 'M4 EVENTS',
        subtitle: 'Stay updated with our latest upcoming events.',
        typeIcon: LucideIcons.calendar,
        emptyMessage: 'No event posts found',
        contentType: 'event',
      ),
    ),
    GoRoute(
      path: '/blog',
      builder: (context, state) => const GuestContentHubScreen(
        title: 'M4 BLOG',
        subtitle: 'Stay updated with our latest insights and news.',
        typeIcon: LucideIcons.fileText,
        emptyMessage: 'No blog posts found',
        contentType: 'blog',
      ),
    ),
    GoRoute(path: '/about', builder: (context, state) => const AboutScreen()),
    GoRoute(
      path: '/communities',
      builder: (context, state) => const CommunityListScreen(),
    ),
    GoRoute(
      path: '/projects',
      builder: (context, state) => Theme(
        // Green showcase, same as the Properties tab in every shell.
        data: M4Theme.darkTheme,
        child: const ProjectListScreen(),
      ),
    ),
    GoRoute(
      path: '/careers',
      builder: (context, state) => const CareersScreen(),
    ),
    GoRoute(
      path: '/contact',
      builder: (context, state) => const ContactScreen(),
    ),
    GoRoute(
      path: '/communities/:id',
      builder: (context, state) => CommunityDetailScreen(
        community: state.extra ?? {'_id': state.pathParameters['id']!},
      ),
    ),
    GoRoute(
      path: '/communities/:slug/projects',
      builder: (context, state) =>
          CommunityProjectsListScreen(slug: state.pathParameters['slug']!),
    ),
    GoRoute(
      path: '/guest/privacy-policy',
      builder: (context, state) =>
          const PageDetailScreen(slug: 'privacy-policy'),
    ),
    GoRoute(
      path: '/projects/:id',
      builder: (context, state) => GuestProjectDetailScreen(
        projectId: state.pathParameters['id']!,
        projectData: state.extra as Map<String, dynamic>?,
      ),
    ),
    GoRoute(
      path: '/custom-views',
      builder: (context, state) {
        final authState = ProviderScope.containerOf(context).read(authProvider);
        if (authState.status == AuthStatus.authenticated) {
          return const CustomViewsScreen();
        }
        return const GuestCustomViewsScreen();
      },
    ),
  ],
);

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  /// The opening screen's green (OnboardingScreen).
  static const background = Color(0xFF0C312B);

  @override
  Widget build(BuildContext context) {
    // Shown after the opening animation while the saved sign-in is still
    // being checked (a slow network can take longer than the animation). It
    // copies the opening screen exactly: same green, logo in the same place,
    // same moving line, so the wait never shows as a different (it used to
    // be black) screen.
    return Scaffold(
      backgroundColor: background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Image.asset(
                'assets/m4_family_logo.png',
                width: 220,
                fit: BoxFit.contain,
                color: M4Theme.logoCream,
              ),
            ),
          ),
          Positioned(
            bottom: 64,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                width: 160,
                height: 1,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(1),
                ),
                clipBehavior: Clip.antiAlias,
                child:
                    Container(
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.6),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.white.withValues(alpha: 0.4),
                                blurRadius: 4,
                              ),
                            ],
                          ),
                        )
                        .animate(onPlay: (c) => c.repeat())
                        .moveX(
                          begin: -160,
                          end: 160,
                          duration: 1800.ms,
                          curve: Curves.linear,
                        ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PlaceholderScreen extends StatelessWidget {
  final String title;
  const PlaceholderScreen({super.key, required this.title});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(child: Text('Coming Soon: $title')),
    );
  }
}

class ConditionalHomeShell extends ConsumerWidget {
  const ConditionalHomeShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(authProvider.select((s) => s.status));
    final user = ref.watch(authProvider.select((s) => s.user));
    final bootstrapped = ref.watch(authProvider.select((s) => s.bootstrapped));

    // Cold start: show the splash (not the guest shell) until the stored
    // session resolves, then route straight to the correct portal.
    if (!bootstrapped) return const SplashScreen();

    if (status == AuthStatus.authenticated) {
      final role = user?['role']?.toString().toLowerCase();
      if (role == 'cp') {
        return const CpMainShell();
      }
      if (role == 'investor') {
        return const InvestorMainShell();
      }
      // Authenticated but the account has not resolved: hold the splash rather
      // than assuming customer. This fall-through is what let an account with
      // no readable role open the customer portal.
      if (user == null) return const SplashScreen();
      return const MainShell();
    }

    return const GuestMainShell();
  }
}
