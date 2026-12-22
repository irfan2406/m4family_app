import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:m4_mobile/presentation/widgets/nav_style.dart';

/// The floating bottom bar steps out of the way while you read.
///
/// Scrolling a page down slides the bar off the bottom edge, so it no longer
/// covers the last items (a profile's LOG OUT button sat under it). Any scroll
/// back up, reaching the top of the page, changing tab or closing the menu
/// brings it straight back. Used by every portal's shell (guest, customer,
/// CP, investor), so the behaviour is the same everywhere.
///
/// Wiring, in a shell:
/// * hold one [NavAutoHideController];
/// * wrap the tab pages in [NavAutoHideListener];
/// * wrap the bar in [NavAutoHideBar];
/// * call [NavAutoHideController.show] when the tab changes or the menu closes.
class NavAutoHideController extends ValueNotifier<bool> {
  NavAutoHideController() : super(true);

  /// True while the bar is on screen.
  bool get visible => value;

  void show() => value = true;
  void hide() => value = false;
}

/// For a page pushed over the shell that draws its own bar
/// ([PortalBottomNav]: Who we are, Contact, Help Center, Raise a Ticket,
/// Schedule a Visit): wrap the page's Scaffold in this, and the bar inside it
/// hides while the page scrolls down, like the main tabs' bar.
class NavAutoHideScope extends StatefulWidget {
  const NavAutoHideScope({super.key, required this.child});

  final Widget child;

  /// The controller of the nearest scope, or null when there is none (the
  /// bar then simply stays put).
  static NavAutoHideController? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_NavAutoHideInherited>()
      ?.controller;

  @override
  State<NavAutoHideScope> createState() => _NavAutoHideScopeState();
}

class _NavAutoHideScopeState extends State<NavAutoHideScope> {
  final _controller = NavAutoHideController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _NavAutoHideInherited(
    controller: _controller,
    child: NavAutoHideListener(controller: _controller, child: widget.child),
  );
}

class _NavAutoHideInherited extends InheritedWidget {
  const _NavAutoHideInherited({required this.controller, required super.child});

  final NavAutoHideController controller;

  @override
  bool updateShouldNotify(_NavAutoHideInherited old) =>
      old.controller != controller;
}

/// Watches the tab pages' vertical scrolling and tells [controller] when to
/// hide or show the bar. Sideways scrolling (photo carousels, tab swipes) is
/// ignored, and so is scrolling inside a side menu. The notifications carry
/// on to any other listener.
class NavAutoHideListener extends StatelessWidget {
  const NavAutoHideListener({
    super.key,
    required this.controller,
    required this.child,
  });

  final NavAutoHideController controller;
  final Widget child;

  /// Whether [n] is page scrolling that should move the bar: vertical, and
  /// not the side menu's own list.
  static bool _isPageScroll(ScrollNotification n) =>
      n.metrics.axis == Axis.vertical &&
      n.context?.findAncestorWidgetOfExactType<Drawer>() == null;

  /// Hides or shows the bar of [controller] for one scroll notification.
  static void apply(NavAutoHideController controller, ScrollNotification n) {
    if (!_isPageScroll(n)) return;
    if (n is UserScrollNotification) {
      // reverse = the finger pushes the page up, reading further down.
      if (n.direction == ScrollDirection.reverse) {
        controller.hide();
      } else if (n.direction == ScrollDirection.forward) {
        controller.show();
      }
    } else if (n is ScrollUpdateNotification &&
        n.metrics.pixels <= n.metrics.minScrollExtent) {
      // Back at the top (or pulled past it): always show.
      controller.show();
    }
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: (n) {
          apply(controller, n);
          return false;
        },
        child: child,
      );
}

/// Every other page that draws the bar itself (booking pages, partner pages,
/// Notifications, Communities, Content Hub…): one listener at the app root
/// notes which page each scroll happened on, and [M4BottomNav] follows its
/// own page's state through [controllerFor]. So any page with the bar hides
/// it on scroll, including pages added later, with no per-page wiring.
/// Scrolling inside a sheet or dialog belongs to that sheet's own route, so it
/// never moves the page's bar.
class NavAutoHideRoot extends StatelessWidget {
  const NavAutoHideRoot({super.key, required this.child});

  final Widget child;

  static final Expando<NavAutoHideController> _byRoute = Expando('navAutoHide');

  /// The hide/show state of [route]'s bar (made on first use, dropped with
  /// the route).
  static NavAutoHideController controllerFor(Route<dynamic> route) =>
      _byRoute[route] ??= NavAutoHideController();

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: (n) {
          final ctx = n.context;
          final route = ctx == null ? null : ModalRoute.of(ctx);
          if (route != null) {
            NavAutoHideListener.apply(controllerFor(route), n);
          }
          return false;
        },
        child: child,
      );
}

/// The bar, slid off the bottom edge while [controller] says hidden. A hidden
/// bar takes no taps. With TalkBack / VoiceOver on it never hides, so it is
/// always reachable.
class NavAutoHideBar extends StatelessWidget {
  const NavAutoHideBar({
    super.key,
    required this.controller,
    required this.child,
  });

  final NavAutoHideController controller;
  final Widget child;

  /// How far the bar travels when hidden, in bar heights: a little past one,
  /// so its shadow leaves the screen too.
  static const Offset hiddenOffset = Offset(0, 1.3);

  @override
  Widget build(BuildContext context) {
    final alwaysShow = MediaQuery.accessibleNavigationOf(context);
    return ValueListenableBuilder<bool>(
      valueListenable: controller,
      child: child,
      builder: (context, visible, bar) {
        final shown = visible || alwaysShow;
        return IgnorePointer(
          ignoring: !shown,
          child: AnimatedSlide(
            offset: shown ? Offset.zero : hiddenOffset,
            duration: M4Nav.animation,
            curve: M4Nav.curve,
            child: AnimatedOpacity(
              opacity: shown ? 1 : 0,
              duration: M4Nav.animation,
              curve: M4Nav.curve,
              child: bar,
            ),
          ),
        );
      },
    );
  }
}

/// Space to leave under a tab page's last item so it comes to rest above the
/// floating bar, on every phone: the shells report the bar's footprint
/// (including the phone's own gesture/button area) as the bottom padding, and
/// this adds a comfortable gap on top. A fixed number (96, 120) was too small
/// on phones with a taller button area, so LOG OUT ended up under the bar.
double navBarClearance(BuildContext context) =>
    MediaQuery.paddingOf(context).bottom + 24;
