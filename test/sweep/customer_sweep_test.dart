import 'package:flutter_test/flutter_test.dart';
import 'package:m4_mobile/presentation/widgets/main_shell.dart';

import 'sweep_support.dart';

/// Every customer page and main tab, at every phone size and text size in
/// sweep_support.dart. Prints each layout fault as a SWEEP line.
void main() {
  testWidgets('customer pages fit every phone', (tester) async {
    await runIgnoringFontFetch(() async {
      final faults = await sweepRoutes(
        tester,
        role: 'customer',
        tabs: navigationProvider,
        tabCount: 11,
        routes: const [
          '/profile/settings',
          '/profile/family',
          '/profile/app-settings',
          '/profile/portfolio',
          '/support/tickets/x1',
          '/search',
          '/projects/premium-upsell',
          '/projects/premium-checkout',
          '/profile/referral',
          '/referral/closed',
          '/my-custom-views',
          '/profile/custom-requests',
          '/support/schedule-visit',
          '/support/logs',
          '/support/documents',
          '/profile/my-property',
          '/profile/legal-vault',
          '/profile/deactivate',
          '/support',
          '/support/contact',
          '/notifications',
          '/media',
          '/highlights',
          '/events',
          '/blog',
          '/about',
          '/communities',
          '/projects',
          '/careers',
          '/contact',
          '/communities/mazgaon',
          '/communities/mazgaon/projects',
          '/projects/p1',
          '/custom-views',
        ],
      );
      // ignore: avoid_print
      for (final f in faults) print('SWEEP $f');
      // ignore: avoid_print
      print('SWEEP-DONE customer ${faults.length}');
      // Nothing may run past the screen edge on any page, phone or text
      // size. (Other notices come from the canned test data.)
      expect(
        faults.where((f) => f.message.contains('overflowed')).toList(),
        isEmpty,
      );
    });
  }, timeout: const Timeout(Duration(minutes: 20)));
}
