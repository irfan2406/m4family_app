import 'package:flutter_test/flutter_test.dart';
import 'package:m4_mobile/presentation/providers/cp_shell_provider.dart';

import 'sweep_support.dart';

/// Every cp page and main tab, at every phone size and text size in
/// sweep_support.dart. Prints each layout fault as a SWEEP line.
void main() {
  testWidgets('cp pages fit every phone', (tester) async {
    await runIgnoringFontFetch(() async {
      final faults = await sweepRoutes(
        tester,
        role: 'cp',
        tabs: cpNavigationIndexProvider,
        tabCount: 6,
        routes: const [
          '/cp/dashboard',
          '/cp/referral',
          '/cp/payments',
          '/cp/tracker',
          '/cp/hub/analytics',
          '/cp/hub/calculator',
          '/cp/hub/network',
          '/cp/hub/reports',
          '/cp/hub/insights',
          '/cp/booking/my-bookings',
          '/cp/booking/site-visit',
          '/cp/booking/schedule-visit',
          '/cp/booking/inquiry',
          '/cp/settings',
          '/cp/profile/settings',
          '/cp/profile/ticket-logs',
          '/cp/elite/cp-connect',
          '/cp/elite/investor-connect',
          '/cp/elite',
          '/cp/elite/residential-connect',
          '/cp/booking/start',
          '/cp/booking/payment-plan',
          '/cp/booking/confirmation',
          '/cp/booking/token-payment',
          '/cp/referral/redeem',
          '/cp/payments/x1',
          '/cp/notifications',
          '/cp/communities',
          '/cp/communities/mazgaon',
          '/cp/communities/mazgaon/projects',
          '/cp/events',
          '/cp/highlights',
          '/cp/media',
          '/cp/support/help-center',
          '/cp/help',
          '/cp/support/tickets',
          '/cp/support/tickets/x1',
          '/cp/support/new-ticket',
          '/cp/support/logs',
          '/cp/documents',
          '/cp/documents/x1',
          '/cp/customization',
          '/cp/customization/detail',
          '/cp/custom-views',
          '/cp/search',
          '/cp/about',
          '/cp/careers',
          '/cp/privacy-policy',
          '/cp/projects/premium-upsell',
          '/cp/projects/premium-upsell/checkout',
          '/cp/profile/app-settings',
          '/cp/profile/portfolio',
          '/cp/security',
          '/cp/change-password',
          '/cp/tax-reports/x1',
          '/cp/profile/details',
          '/cp/profile/delete-account',
          '/cp/profile/employees',
          '/cp/profile/purge-cache',
          '/cp/tax-reports',
          '/cp/hub',
          '/cp/updates',
          '/cp/visits',
          '/cp/blog',
          '/cp/contact',
          '/cp/support',
          '/cp/projects',
          '/cp/projects/p1',
        ],
      );
      // ignore: avoid_print
      for (final f in faults) print('SWEEP $f');
      // ignore: avoid_print
      print('SWEEP-DONE cp ${faults.length}');
      // Nothing may run past the screen edge on any page, phone or text
      // size. (Other notices come from the canned test data.)
      expect(
        faults.where((f) => f.message.contains('overflowed')).toList(),
        isEmpty,
      );
    });
  }, timeout: const Timeout(Duration(minutes: 20)));
}
