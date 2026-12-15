import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'nav_style.dart';

/// Wraps a shell body so a sideways swipe moves to the next/previous tab.
///
/// This adds no navigation of its own: it calls back with the new index and the
/// shell sets the same provider its bottom bar already sets, so routes, deep
/// links and back behaviour are untouched.
///
/// Only a clearly sideways, one-finger swipe counts ([_SidewaysSwipe]).
/// Scrolling up or down never changes the tab, however slanted the thumb's
/// path — also on a page too short to scroll, where no scroll view competes for
/// the gesture. Carousels inside the page still win over this.
class NavSwipe extends StatelessWidget {
  const NavSwipe({
    super.key,
    required this.index,
    required this.count,
    required this.onIndexChanged,
    required this.child,
    this.order,
  });

  final int index;
  final int count;
  final ValueChanged<int> onIndexChanged;
  final Widget child;

  /// The tabs in the order the bottom bar shows them, when that differs from
  /// index order (WHO WE ARE sits mid-bar but is the shell's last tab). A
  /// swipe then moves to the neighbouring icon on the bar. A tab that is not
  /// on the bar (opened from the menu) has no neighbour, so it stays put.
  final List<int>? order;

  /// Finger to the left brings in the tab on the right, and the reverse. With
  /// no tab on that side nothing happens.
  void _move(int step) {
    final barOrder = order ?? [for (var i = 0; i < count; i++) i];
    final pos = barOrder.indexOf(index);
    if (pos < 0) return;
    final next = pos + step;
    if (next < 0 || next >= barOrder.length) return;
    onIndexChanged(barOrder[next]);
  }

  @override
  Widget build(BuildContext context) {
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: {
        _SidewaysSwipe: GestureRecognizerFactoryWithHandlers<_SidewaysSwipe>(
          () => _SidewaysSwipe(debugOwner: this),
          (swipe) => swipe.onEnd = (details) {
            final velocity = details.primaryVelocity ?? 0;
            if (velocity.abs() < M4Nav.swipeVelocity) return;
            // The finger must leave in the direction it travelled.
            if (!swipe.isSideways || velocity.sign != swipe.travelled.sign) {
              return;
            }
            _move(velocity < 0 ? 1 : -1);
          },
        ),
      },
      child: child,
    );
  }
}

/// A horizontal drag that also watches how far the finger went up or down.
///
/// The stock recognizer reports sideways movement only, so a mostly vertical
/// swipe with a little drift looks the same as a real sideways one.
class _SidewaysSwipe extends HorizontalDragGestureRecognizer {
  _SidewaysSwipe({super.debugOwner});

  /// How far the finger must travel sideways to change the tab.
  static const double _minDistance = 48;

  /// Sideways travel must be at least this many times the vertical travel
  /// (2 = within about 27° of level).
  static const double _levelRatio = 2;

  int? _finger;
  bool _isDown = false;
  bool _severalFingers = false;
  Offset _start = Offset.zero;
  double _dx = 0;
  double _maxDy = 0;

  /// Net sideways travel: negative to the left.
  double get travelled => _dx;

  bool get _isLevel => !_severalFingers && _dx.abs() >= _levelRatio * _maxDy;

  /// Whether the finished gesture was a real sideways swipe.
  bool get isSideways => _isLevel && _dx.abs() >= _minDistance;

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
    }
    super.handleEvent(event);
  }

  /// Leaves a slanted drag to the page's own scrolling.
  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) =>
      _isLevel &&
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
