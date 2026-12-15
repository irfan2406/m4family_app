import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m4_mobile/presentation/widgets/cp_bottom_nav.dart';
import 'package:m4_mobile/presentation/widgets/nav_swipe.dart';
import 'package:m4_mobile/presentation/widgets/navigation_pill.dart';

/// Swiping between the bottom-bar tabs (all 4 portals). Scrolling up or down
/// with a slightly slanted thumb used to change the tab, because only the
/// sideways speed was checked.
void main() {
  late int tab;
  late ScrollController scroll;
  late ScrollController carousel;

  /// The partner shell's tabs by default. [long] is a page that scrolls; a
  /// short one (like My Profile) has nothing to scroll.
  Future<void> pump(
    WidgetTester tester, {
    int start = 1,
    bool long = false,
    List<int>? order = CpBottomNav.tabOrder,
    int count = 6,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);
    tab = start;
    scroll = ScrollController();
    carousel = ScrollController();
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => NavSwipe(
            index: tab,
            count: count,
            order: order,
            onIndexChanged: (i) => setState(() => tab = i),
            child: SingleChildScrollView(
              controller: scroll,
              child: Column(
                children: [
                  SizedBox(
                    height: 100,
                    child: ListView(
                      key: const Key('carousel'),
                      controller: carousel,
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (var i = 0; i < 9; i++)
                          SizedBox(width: 200, child: Text('card $i')),
                      ],
                    ),
                  ),
                  SizedBox(height: long ? 3000 : 400),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Moves a finger through [steps], 16 ms apart, like a real fling.
  Future<void> swipe(
    WidgetTester tester,
    List<Offset> steps, {
    Offset from = const Offset(180, 450),
  }) async {
    final g = await tester.startGesture(from);
    var time = Duration.zero;
    for (final step in steps) {
      time += const Duration(milliseconds: 16);
      await g.moveBy(step, timeStamp: time);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up(timeStamp: time + const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
  }

  List<Offset> straight(double dx, double dy) => List.filled(8, Offset(dx, dy));

  for (final long in [false, true]) {
    group(long ? 'page that scrolls' : 'short page (My Profile)', () {
      // Sideways drift of a thumb scrolling up or down.
      for (final (dx, dy) in const [
        (0.0, -20.0),
        (0.0, 20.0),
        (6.0, -20.0),
        (-6.0, -20.0),
        (6.0, 20.0),
        (-6.0, 20.0),
        (12.0, -20.0),
        (-12.0, 20.0),
        (-18.0, -18.0),
        (20.0, 18.0),
      ]) {
        testWidgets('moving $dx,$dy keeps the tab', (tester) async {
          await pump(tester, long: long);
          await swipe(tester, straight(dx, dy));
          expect(tab, 1);
        });
      }

      testWidgets('an up swipe that curls sideways at the end keeps the tab', (
        tester,
      ) async {
        await pump(tester, long: long);
        await swipe(tester, [
          ...List.filled(6, const Offset(1, -22)),
          ...List.filled(4, const Offset(-16, -3)),
        ]);
        expect(tab, 1);
      });

      testWidgets('a sideways swipe moves to the tab on that side', (
        tester,
      ) async {
        await pump(tester, long: long);
        await swipe(tester, straight(-20, 0));
        expect(tab, 2, reason: 'finger left: the icon on the right');
        await swipe(tester, straight(20, 0));
        expect(tab, 1, reason: 'finger right: back again');
        // A natural swipe is never perfectly level.
        await swipe(tester, straight(-20, 5));
        expect(tab, 2);
        await swipe(tester, straight(20, -5));
        expect(tab, 1);
      });

      testWidgets('a flick back at the end does not go the other way', (
        tester,
      ) async {
        await pump(tester, long: long);
        await swipe(tester, [
          ...List.filled(8, const Offset(-20, 0)),
          ...List.filled(4, const Offset(14, 0)),
        ]);
        expect(tab, 1);
      });

      testWidgets('a tiny sideways flick keeps the tab', (tester) async {
        await pump(tester, long: long);
        await swipe(tester, straight(-4, 0));
        expect(tab, 1);
      });
    });
  }

  testWidgets('a slanted swipe scrolls the page instead', (tester) async {
    await pump(tester, long: true);
    await swipe(tester, straight(-16, -14));
    expect(scroll.offset, greaterThan(50));
    expect(tab, 1);
  });

  testWidgets('a carousel still scrolls sideways without changing the tab', (
    tester,
  ) async {
    await pump(tester, long: true);
    await swipe(tester, straight(-20, 0), from: const Offset(300, 50));
    expect(carousel.offset, greaterThan(50));
    expect(tab, 1);
  });

  testWidgets('two fingers never change the tab', (tester) async {
    await pump(tester);
    final a = await tester.startGesture(const Offset(150, 450), pointer: 11);
    final b = await tester.startGesture(const Offset(220, 450), pointer: 12);
    var time = Duration.zero;
    for (var i = 0; i < 8; i++) {
      time += const Duration(milliseconds: 16);
      await a.moveBy(const Offset(-15, 0), timeStamp: time);
      await b.moveBy(const Offset(15, 0), timeStamp: time);
    }
    await a.up(timeStamp: time);
    await b.up(timeStamp: time);
    await tester.pumpAndSettle();
    expect(tab, 1);
  });

  testWidgets('no page on that side: nothing changes', (tester) async {
    // Partner bar: My Profile (4) is last, Home (0) is first.
    await pump(tester, start: 4);
    await swipe(tester, straight(-20, 0));
    expect(tab, 4);
    await pump(tester, start: 0);
    await swipe(tester, straight(20, 0));
    expect(tab, 0);
  });

  testWidgets('swiping follows the icons on the bar, one at a time', (
    tester,
  ) async {
    await pump(tester, start: 0);
    final seen = [tab];
    for (var i = 0; i < 7; i++) {
      await swipe(tester, straight(-20, 0));
      if (tab != seen.last) seen.add(tab);
    }
    expect(seen, CpBottomNav.tabOrder);
  });

  testWidgets('a page opened from the menu has no neighbours', (tester) async {
    // Customer shell: Custom Views (6) is not on the bar.
    for (final dx in [-20.0, 20.0]) {
      await pump(tester, start: 6, order: NavigationPill.tabOrder, count: 11);
      await swipe(tester, straight(dx, 0));
      expect(tab, 6);
    }
  });

  testWidgets('the guest bar, in plain order, still swipes', (tester) async {
    await pump(tester, start: 0, order: null, count: 3);
    await swipe(tester, straight(20, 0));
    expect(tab, 0);
    await swipe(tester, straight(-20, 0));
    expect(tab, 1);
    await swipe(tester, straight(-20, 0));
    await swipe(tester, straight(-20, 0));
    expect(tab, 2);
  });
}
