import 'package:flutter_test/flutter_test.dart';
import 'package:m4_mobile/presentation/providers/investor_shell_provider.dart';

import 'sweep_support.dart';

/// Every investor page and main tab, at every phone size and text size in
/// sweep_support.dart. Prints each layout fault as a SWEEP line.
void main() {
  testWidgets('investor pages fit every phone', (tester) async {
    await runIgnoringFontFetch(() async {
      final faults = await sweepRoutes(
        tester,
        role: 'investor',
        tabs: investorNavigationIndexProvider,
        tabCount: 5,
        routes: const [
          '/investor/home',
          '/investor/projects',
          '/investor/support',
          '/investor/profile',
          '/investor/portfolio',
          '/investor/profile/portfolio',
          '/investor/payments',
          '/investor/payments/x1',
          '/investor/installments',
          '/investor/tax-reports',
          '/investor/tax-reports/x1',
          '/investor/documents',
          '/investor/documents/x1',
          '/investor/projects/premium-upsell',
          '/investor/projects/premium-upsell/checkout',
          '/investor/projects/p1',
          '/investor/projects/p1/3d-view',
          '/investor/elite',
          '/investor/elite/cp-connect',
          '/investor/elite/investor-connect',
          '/investor/elite/residential-connect',
          '/investor/referral',
          '/investor/referral/active',
          '/investor/referral/closed',
          '/investor/referral/redeem',
          '/investor/cp',
          '/investor/settings',
          '/investor/security',
          '/investor/change-password',
          '/investor/set-password',
          '/investor/profile/details',
          '/investor/profile/change-password',
          '/investor/profile/delete-account',
          '/investor/profile/purge-cache',
          '/investor/profile/family',
          '/investor/profile/app-settings',
          '/investor/profile/ticket-logs',
          '/investor/profile/ticket-logs/new',
          '/investor/communities',
          '/investor/communities/mazgaon',
          '/investor/communities/mazgaon/projects',
          '/investor/notifications',
          '/investor/search',
          '/investor/custom-views',
          '/investor/my-custom-views',
          '/investor/about',
          '/investor/careers',
          '/investor/contact',
          '/investor/privacy-policy',
          '/investor/help',
          '/investor/events',
          '/investor/highlights',
          '/investor/media',
          '/investor/blog',
          '/investor/support/help-center',
          '/investor/support/logs',
          '/investor/support/new-ticket',
          '/investor/support/tickets',
          '/investor/support/tickets/x1',
          '/investor/booking/start',
          '/investor/booking/inquiry',
          '/investor/booking/site-visit',
          '/investor/booking/payment-plan',
          '/investor/booking/token-payment',
          '/investor/booking/confirmation',
          '/investor/booking/my-bookings',
        ],
      );
      // ignore: avoid_print
      for (final f in faults) print('SWEEP $f');
      // ignore: avoid_print
      print('SWEEP-DONE investor ${faults.length}');
      // Nothing may run past the screen edge on any page, phone or text
      // size. (Other notices come from the canned test data.)
      expect(
        faults.where((f) => f.message.contains('overflowed')).toList(),
        isEmpty,
      );
    });
  }, timeout: const Timeout(Duration(minutes: 20)));
}
