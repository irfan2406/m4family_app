import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m4_mobile/presentation/widgets/cp_bottom_nav.dart';
import 'package:m4_mobile/presentation/widgets/nav_swipe.dart';
import 'package:m4_mobile/presentation/widgets/navigation_pill.dart';

/// Records when a page is first built, and has state to lose.
class _Counter extends StatefulWidget {
  const _Counter(this.page, this.built);
  final int page;
  final List<int> built;
  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int taps = 0;
  @override
  void initState() {
    super.initState();
    widget.built.add(widget.page);
  }

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => setState(() => taps++),
    child: Text('page ${widget.page} tapped $taps'),
  );
}

/// Swiping between the bottom-bar tabs (all 4 portals). Scrolling up or down
/// with a slightly slanted thumb used to change the tab, because only the
/// sideways speed was checked.
void main() {
  late int tab;
  late ScrollController scroll;
  late ScrollController carousel;
  late void Function(int) setTab;
  late List<int> changes;
  late List<int> built;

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
    changes = [];
    built = [];
    scroll = ScrollController();
    carousel = ScrollController();
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            setTab = (i) => setState(() => tab = i);
            return NavSwipe(
              index: tab,
              order: order,
              backgroundOf: (i) => i == 2 ? Colors.green : Colors.white,
              onIndexChanged: (i) {
                changes.add(i);
                setState(() => tab = i);
              },
              children: [
                for (var page = 0; page < count; page++)
                  SingleChildScrollView(
                    key: Key('page $page'),
                    controller: page == start ? scroll : null,
                    child: Column(
                      children: [
                        SizedBox(
                          height: 100,
                          child: ListView(
                            controller: page == start ? carousel : null,
                            scrollDirection: Axis.horizontal,
                            children: [
                              for (var i = 0; i < 9; i++)
                                SizedBox(width: 200, child: Text('card $i')),
                            ],
                          ),
                        ),
                        _Counter(page, built),
                        SizedBox(height: long ? 3000 : 400),
                      ],
                    ),
                  ),
              ],
            );
          },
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

  group('the page follows the finger', () {
    double left(WidgetTester tester, int page) =>
        tester.getTopLeft(find.byKey(Key('page $page'))).dx;

    /// A finger held down after moving [dx] in steps, past the start distance.
    Future<TestGesture> hold(WidgetTester tester, double dx) async {
      final g = await tester.startGesture(const Offset(180, 450));
      for (var i = 0; i < 10; i++) {
        await g.moveBy(
          Offset(dx / 10, 0),
          timeStamp: Duration(milliseconds: 16 * (i + 1)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      return g;
    }

    /// Lifts the finger after a pause, so there is no fling.
    Future<void> letGo(WidgetTester tester, TestGesture g) async {
      await tester.pump(const Duration(milliseconds: 200));
      await g.up(timeStamp: const Duration(seconds: 2));
    }

    testWidgets('its neighbour slides in right beside it', (tester) async {
      await pump(tester);
      final g = await hold(tester, -100);
      final at = left(tester, 1);
      expect(at, inInclusiveRange(-100, -60));
      expect(left(tester, 2), closeTo(at + 360, 0.01));
      // Each further move is matched exactly, with no lag.
      await g.moveBy(const Offset(-30, 0));
      await tester.pump();
      expect(left(tester, 1), closeTo(at - 30, 0.01));
      // And back through the start: the other neighbour comes in instead.
      await g.moveBy(const Offset(200, 0));
      await tester.pump();
      expect(left(tester, 1), closeTo(at + 170, 0.01));
      expect(left(tester, 0), closeTo(at + 170 - 360, 0.01));
      await letGo(tester, g);
      await tester.pumpAndSettle();
    });

    testWidgets('a short slow drag glides back', (tester) async {
      await pump(tester);
      final g = await hold(tester, -100);
      await letGo(tester, g);
      await tester.pumpAndSettle();
      expect(tab, 1);
      expect(changes, isEmpty);
      expect(left(tester, 1), 0);
    });

    testWidgets('a slow drag past halfway changes the page once', (
      tester,
    ) async {
      await pump(tester);
      final g = await hold(tester, -240);
      await letGo(tester, g);
      await tester.pumpAndSettle();
      expect(changes, [2]);
      expect(left(tester, 2), 0);
    });

    testWidgets('the release carries on from where the finger left', (
      tester,
    ) async {
      await pump(tester);
      final g = await hold(tester, -150);
      final from = left(tester, 2);
      await g.up(timeStamp: const Duration(milliseconds: 161));
      expect(tab, 2);
      await tester.pump();
      expect(left(tester, 2), closeTo(from, 0.01), reason: 'no jump');
      // Steadily to rest, never back and never past it.
      var last = from;
      var frames = 0;
      while (tester.binding.hasScheduledFrame && frames < 120) {
        await tester.pump(const Duration(milliseconds: 8));
        final now = left(tester, 2);
        expect(now, inInclusiveRange(0, last));
        last = now;
        frames++;
      }
      expect(last, 0);
      expect(frames * 8, lessThan(500));
    });

    testWidgets('a sideways swipe that arcs, as a thumb does, still counts', (
      tester,
    ) async {
      await pump(tester, long: true);
      await swipe(tester, [
        ...List.filled(4, const Offset(-16, -3)),
        ...List.filled(5, const Offset(-16, -18)),
      ]);
      expect(changes, [2]);
    });

    testWidgets('one that turns into an up swipe goes back', (tester) async {
      await pump(tester, long: true);
      await swipe(tester, [
        ...List.filled(3, const Offset(-10, 0)),
        ...List.filled(8, const Offset(-8, -24)),
      ]);
      expect(tab, 1);
      expect(left(tester, 1), 0);
    });

    testWidgets('with no page on that side the edge holds still', (
      tester,
    ) async {
      await pump(tester, start: 4);
      final g = await hold(tester, -150);
      expect(left(tester, 4), 0);
      await letGo(tester, g);
      await tester.pumpAndSettle();
      expect(tab, 4);
    });

    testWidgets('scrolling up or down never moves the page sideways', (
      tester,
    ) async {
      for (final long in [false, true]) {
        await pump(tester, long: long);
        final g = await tester.startGesture(const Offset(180, 450));
        for (final step in [
          ...List.filled(6, const Offset(3, -20)),
          ...List.filled(8, const Offset(-20, -2)),
        ]) {
          await g.moveBy(step);
          await tester.pump();
          expect(left(tester, 1), 0);
        }
        await letGo(tester, g);
        await tester.pumpAndSettle();
        expect(tab, 1);
      }
    });

    testWidgets('a new swipe catches a page still gliding', (tester) async {
      await pump(tester);
      final g = await hold(tester, -150);
      await g.up(timeStamp: const Duration(milliseconds: 161));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(left(tester, 2), greaterThan(1));
      await swipe(tester, straight(-20, 0));
      expect(changes, [2, 5]);
      expect(left(tester, 5), 0);
    });

    testWidgets('a second finger stops it changing the page', (tester) async {
      await pump(tester);
      final g = await hold(tester, -240);
      final b = await tester.startGesture(const Offset(300, 600), pointer: 9);
      await letGo(tester, g);
      await b.up(timeStamp: const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(tab, 1);
      expect(left(tester, 1), 0);
    });

    testWidgets('a tap on the bar shows the page at once', (tester) async {
      await pump(tester);
      setTab(4);
      await tester.pump();
      expect(left(tester, 4), 0);
      expect(find.byKey(const Key('page 1')), findsNothing);
      await tester.pump(const Duration(milliseconds: 50));
      expect(left(tester, 4), 0, reason: 'no slide');
    });

    testWidgets('a tap on the bar during a glide wins', (tester) async {
      await pump(tester);
      final g = await hold(tester, -150);
      await g.up(timeStamp: const Duration(milliseconds: 161));
      await tester.pump(const Duration(milliseconds: 30));
      setTab(0);
      await tester.pumpAndSettle();
      expect(tab, 0);
      expect(left(tester, 0), 0);
    });

    testWidgets('pages build when first needed and keep their state', (
      tester,
    ) async {
      await pump(tester);
      expect(built, [1]);
      await tester.tap(find.text('page 1 tapped 0'));
      await swipe(tester, straight(-20, 0));
      expect(built, [1, 2]);
      await swipe(tester, straight(20, 0));
      expect(find.text('page 1 tapped 1'), findsOneWidget);
      expect(built, [1, 2]);
    });

    testWidgets('each page keeps its own colour during the slide', (
      tester,
    ) async {
      await pump(tester);
      Color behind(int page) => tester
          .widget<ColoredBox>(
            find
                .ancestor(
                  of: find.byKey(Key('page $page')),
                  matching: find.byType(ColoredBox),
                )
                .first,
          )
          .color;
      final g = await hold(tester, -150);
      expect(behind(1), Colors.white);
      expect(behind(2), Colors.green);
      await g.up(timeStamp: const Duration(milliseconds: 161));
      await tester.pump(const Duration(milliseconds: 16));
      expect(behind(1), Colors.white);
      expect(behind(2), Colors.green);
      await tester.pumpAndSettle();
    });
  });
}
