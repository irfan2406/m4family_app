import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import 'nav_style.dart';
import 'status_bar_icons.dart';

/// The body of a portal shell: its tabs, and the sideways swipe between them.
///
/// The page follows the finger with its neighbour sliding in beside it, then
/// glides into place (or back) on release. A tab chosen any other way — a tap
/// on the bar, the menu, the back button — appears at once, as before.
///
/// This adds no navigation of its own: it calls back with the new index and the
/// shell sets the same provider its bottom bar already sets, so routes, deep
/// links and back behaviour are untouched.
///
/// Only a clearly sideways, one-finger swipe counts ([_SidewaysSwipe]).
/// Scrolling up or down never moves the page, however slanted the thumb's
/// path — also on a page too short to scroll, where no scroll view competes for
/// the gesture. Carousels inside the page still win over this.
///
/// Each tab is built the first time it is shown (or swiped towards), then kept
/// alive with its state, scroll position and data. Building every tab at launch
/// made hidden tabs compete with the home screen for data and photos.
class NavSwipe extends StatefulWidget {
  const NavSwipe({
    super.key,
    required this.index,
    required this.onIndexChanged,
    required this.children,
    required this.backgroundOf,
    this.order,
    this.alwaysBuilt = const {},
  });

  final int index;
  final ValueChanged<int> onIndexChanged;

  /// The shell's tabs, by index.
  final List<Widget> children;

  /// The colour behind each tab. Some tabs (Support) have none of their own,
  /// and two tabs of different colours are on screen during a slide.
  final Color Function(int index) backgroundOf;

  /// The tabs in the order the bottom bar shows them, when that differs from
  /// index order (WHO WE ARE sits mid-bar but is the shell's last tab). A
  /// swipe then moves to the neighbouring icon on the bar. A tab that is not
  /// on the bar (opened from the menu) has no neighbour, so it stays put.
  final List<int>? order;

  /// Tabs built from the start, for one whose mere presence matters (the
  /// customer Notifications list keeps the sidebar's unread badge fresh).
  final Set<int> alwaysBuilt;

  @override
  State<NavSwipe> createState() => _NavSwipeState();
}

class _NavSwipeState extends State<NavSwipe>
    with SingleTickerProviderStateMixin {
  /// Past this share of the width the page changes even without a fling.
  static const double _halfway = 0.4;

  /// Quick, and never swings past its resting place.
  static final SpringDescription _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 420,
    ratio: 1.05,
  );

  /// Where the current page sits, in page widths: 0 at rest, negative when it
  /// is off to the left (the next page showing), positive to the right.
  late final AnimationController _position = AnimationController.unbounded(
    vsync: this,
    value: 0,
  )..addListener(_updateBeside);

  final Set<int> _built = {};
  late int _current = widget.index;

  /// The neighbour on screen while the page is off its resting place.
  int? _beside;

  bool _following = false;
  double _grabbedAt = 0;
  double _width = 1;

  @override
  void didUpdateWidget(NavSwipe oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Changed by a tap, the menu or the back button: show it straight away.
    if (widget.index != _current) {
      _current = widget.index;
      _following = false;
      _beside = null;
      _position.value = 0;
    }
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  /// The tab [step] places along the bar, or null when there is none.
  int? _neighbour(int step) {
    final order =
        widget.order ?? [for (var i = 0; i < widget.children.length; i++) i];
    final at = order.indexOf(_current);
    if (at < 0) return null;
    final next = at + step;
    return next < 0 || next >= order.length ? null : order[next];
  }

  void _updateBeside() {
    final at = _position.value;
    final beside = at == 0 ? null : _neighbour(at < 0 ? 1 : -1);
    if (beside != _beside) setState(() => _beside = beside);
  }

  void _follow(_SidewaysSwipe swipe) {
    if (!swipe.isLeading) return;
    if (!_following) {
      _following = true;
      _position.stop();
      _grabbedAt = _position.value;
    }
    // No page on that side: the edge holds still.
    _position.value = (_grabbedAt + swipe.led / _width).clamp(
      _neighbour(1) == null ? 0.0 : -1.0,
      _neighbour(-1) == null ? 0.0 : 1.0,
    );
  }

  void _release(_SidewaysSwipe swipe, double velocity) {
    if (!_following) return;
    _following = false;
    final at = _position.value;
    if (at == 0) return;

    // The finger must leave towards the side the page has moved to.
    final isFling = velocity.abs() >= M4Nav.swipeVelocity;
    final moves = isFling
        ? velocity.sign == at.sign && swipe.isSideways
        : at.abs() >= _halfway && !swipe.severalFingers;
    final next = moves ? _neighbour(at < 0 ? 1 : -1) : null;
    if (next != null) {
      // The neighbour becomes the current page, exactly where it is now.
      _current = next;
      _position.value = at - at.sign;
      widget.onIndexChanged(next);
    }
    _settle(velocity / _width);
  }

  void _settle(double velocity) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _position.value = 0;
      return;
    }
    final simulation = _NoOvershoot(
      SpringSimulation(
        _spring,
        _position.value,
        0,
        velocity.clamp(-8.0, 8.0),
        tolerance: Tolerance(distance: 0.5 / _width, velocity: 0.02),
      ),
      from: _position.value,
    );
    _position.animateWith(simulation);
  }

  @override
  Widget build(BuildContext context) {
    _built
      ..add(_current)
      ..addAll(widget.alwaysBuilt);
    if (_beside != null) _built.add(_beside!);

    return StatusBarIcons(
      background: widget.backgroundOf(_current),
      child: RawGestureDetector(
        behavior: HitTestBehavior.translucent,
        gestures: {
          _SidewaysSwipe: GestureRecognizerFactoryWithHandlers<_SidewaysSwipe>(
            () => _SidewaysSwipe(debugOwner: this),
            (swipe) => swipe
              // The same start distance as the page's own scroll views, so the
              // page begins to move as promptly as they do.
              ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context)
              ..onUpdate = ((_) => _follow(swipe))
              ..onEnd = ((details) =>
                  _release(swipe, details.primaryVelocity ?? 0))
              ..onCancel = (() => _release(swipe, 0)),
          ),
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            _width = math.max(1, constraints.maxWidth);
            return Stack(
              fit: StackFit.expand,
              children: [
                for (var i = 0; i < widget.children.length; i++) _page(i),
              ],
            );
          },
        ),
      ),
    );
  }

  /// One tab. The widgets around it never change shape, so its state survives;
  /// its picture is cached on its own layer, so a slide only moves it. A hidden
  /// tab keeps running but cannot hold the keyboard focus.
  Widget _page(int i) {
    final isCurrent = i == _current;
    return Visibility(
      visible: isCurrent || i == _beside,
      maintainState: true,
      maintainAnimation: true,
      child: AnimatedBuilder(
        animation: _position,
        builder: (context, child) {
          final at = _position.value;
          return Transform.translate(
            offset: Offset((isCurrent ? at : at - at.sign) * _width, 0),
            child: child,
          );
        },
        child: RepaintBoundary(
          child: ColoredBox(
            color: widget.backgroundOf(i),
            child: ExcludeFocus(
              excluding: !isCurrent,
              child: _built.contains(i)
                  ? widget.children[i]
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ends the spring where it reaches rest, so the page never swings past it and
/// shows a sliver of the page on the other side.
class _NoOvershoot extends Simulation {
  _NoOvershoot(this._spring, {required this.from});

  final SpringSimulation _spring;
  final double from;

  bool _isPast(double time) => _spring.x(time) * from <= 0;

  @override
  double x(double time) => isDone(time) ? 0 : _spring.x(time);

  @override
  double dx(double time) => isDone(time) ? 0 : _spring.dx(time);

  @override
  bool isDone(double time) => _isPast(time) || _spring.isDone(time);
}

/// A horizontal drag that also watches how far the finger went up or down.
///
/// The stock recognizer reports sideways movement only, so a mostly vertical
/// swipe with a little drift looks the same as a real sideways one. This one
/// decides once, as the finger sets off, which of the two it is.
class _SidewaysSwipe extends HorizontalDragGestureRecognizer {
  _SidewaysSwipe({super.debugOwner});

  /// How far a fling must travel sideways to change the tab.
  static const double _minDistance = 48;

  /// To set off, sideways travel must be at least this many times the vertical
  /// travel (2 = within about 27° of level).
  static const double _levelRatio = 2;

  int? _finger;
  bool _isDown = false;
  bool _severalFingers = false;
  Offset _start = Offset.zero;
  double _dx = 0;
  double _maxDy = 0;

  /// Null until the finger has gone far enough to tell.
  bool? _isSwipe;
  double _ledFrom = 0;

  bool get severalFingers => _severalFingers;

  /// The finger set off sideways and the page should follow it.
  bool get isLeading => (_isSwipe ?? false) && !_severalFingers;

  /// Sideways travel since then: negative to the left.
  double get led => _dx - _ledFrom;

  bool get _isLevel => !_severalFingers && _dx.abs() >= _levelRatio * _maxDy;

  /// Whether the finished gesture went far enough, and more sideways than up or
  /// down. Looser than setting off: a thumb swipes in an arc.
  bool get isSideways =>
      !_severalFingers && _dx.abs() >= _minDistance && _dx.abs() >= _maxDy;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_isDown) {
      _severalFingers = true;
    } else {
      _isDown = true;
      _severalFingers = false;
      _finger = event.pointer;
      _start = event.position;
      _dx = 0;
      _maxDy = 0;
      _isSwipe = null;
      _ledFrom = 0;
    }
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent && event.pointer == _finger) {
      final moved = event.position - _start;
      _dx = moved.dx;
      // The furthest point, so scrolling down and back up still counts.
      _maxDy = math.max(_maxDy, moved.dy.abs());
      if (_isSwipe == null) {
        final slop = computeHitSlop(event.kind, gestureSettings);
        if (_dx.abs() > slop && _isLevel) {
          _isSwipe = true;
          _ledFrom = _dx;
        } else if (_maxDy > slop) {
          _isSwipe = false;
        }
      }
    }
    super.handleEvent(event);
  }

  /// Leaves every other drag to the page's own scrolling.
  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) =>
      isLeading &&
      super.hasSufficientGlobalDistanceToAccept(
        pointerDeviceKind,
        deviceTouchSlop,
      );

  @override
  void didStopTrackingLastPointer(int pointer) {
    super.didStopTrackingLastPointer(pointer);
    _isDown = false;
  }

  @override
  String get debugDescription => 'sideways tab swipe';
}
