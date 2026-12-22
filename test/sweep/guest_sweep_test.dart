import 'package:flutter_test/flutter_test.dart';
import 'package:m4_mobile/presentation/widgets/guest_main_shell.dart';

import 'sweep_support.dart';

/// Every guest page and main tab, at every phone size and text size in
/// sweep_support.dart. Prints each layout fault as a SWEEP line.
void main() {
  testWidgets('guest pages fit every phone', (tester) async {
    await runIgnoringFontFetch(() async {
      final faults = await sweepRoutes(
        tester,
        role: null,
        tabs: guestNavigationProvider,
        tabCount: 5,
        routes: const [
          '/login',
          '/auth/cp/login',
          '/auth/cp/signup',
          '/auth/cp/forgot-password',
          '/investor/login',
          '/guest/profile',
          '/search',
          '/projects/premium-upsell',
          '/projects/premium-checkout',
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
          '/guest/privacy-policy',
          '/projects/p1',
          '/custom-views',
        ],
      );
      // ignore: avoid_print
      for (final f in faults) print('SWEEP $f');
      // ignore: avoid_print
      print('SWEEP-DONE guest ${faults.length}');
      // Nothing may run past the screen edge on any page, phone or text
      // size. (Other notices come from the canned test data.)
      expect(
        faults.where((f) => f.message.contains('overflowed')).toList(),
        isEmpty,
      );
    });
  }, timeout: const Timeout(Duration(minutes: 20)));
}
