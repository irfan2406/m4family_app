import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';

/// Tablets and iPads show the app as a phone-width column in the middle of
/// the screen, with plain brand-green margins on both sides. Phones (upright
/// or sideways) are untouched.
///
/// The app is drawn for phones: on a tablet's full width its pictures and
/// cards grew huge. Inside the column every page — and every pop-up, sheet
/// and toast, since they open inside it — lays out exactly as on a large
/// phone: [MediaQuery] reports the column's size, not the screen's.
class TabletFrame extends StatelessWidget {
  const TabletFrame({super.key, required this.child});

  final Widget child;

  /// A screen whose shorter side is at least this (dp) is a tablet. Every
  /// phone is narrower, even turned sideways; a phone split-screen window or
  /// an iPad Slide Over window is too, so those keep the phone layout.
  static const double tabletShortestSide = 600;

  /// The column's width (dp): a large phone's.
  static const double columnWidth = 480;

  /// The margins: the M4 green of the opening screen.
  static const Color marginColor = M4Theme.deepGreen;

  /// True when [size] (dp) gets the column.
  static bool appliesTo(Size size) => size.shortestSide >= tabletShortestSide;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final size = media.size;
    if (!appliesTo(size)) return child;

    // A notch or system bar beside the screen lies in the margin, not over
    // the column, so the column only keeps what reaches into it.
    final side = (size.width - columnWidth) / 2;
    EdgeInsets inside(EdgeInsets e) => EdgeInsets.fromLTRB(
      math.max(0, e.left - side),
      e.top,
      math.max(0, e.right - side),
      e.bottom,
    );

    return ColoredBox(
      color: marginColor,
      child: Stack(
        children: [
          Center(
            child: DecoratedBox(
              // A soft edge so the column still reads as one sheet where a
              // green page meets the green margin.
              decoration: BoxDecoration(
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 24,
                  ),
                ],
              ),
              child: SizedBox(
                width: columnWidth,
                height: double.infinity,
                child: ClipRect(
                  child: MediaQuery(
                    data: media.copyWith(
                      size: Size(columnWidth, size.height),
                      padding: inside(media.padding),
                      viewPadding: inside(media.viewPadding),
                      viewInsets: inside(media.viewInsets),
                      systemGestureInsets: inside(media.systemGestureInsets),
                    ),
                    child: child,
                  ),
                ),
              ),
            ),
          ),
          // On a tablet the time and battery sit at the screen's far left and
          // right, over the green margins, so they stay white whatever the
          // page under the middle of the status bar asks for. Drawn above the
          // column, this is the style the system reads there.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: math.max(media.viewPadding.top, 1),
            child: const IgnorePointer(
              child: AnnotatedRegion<SystemUiOverlayStyle>(
                value: SystemUiOverlayStyle(
                  statusBarColor: Colors.transparent,
                  statusBarIconBrightness: Brightness.light,
                  statusBarBrightness: Brightness.dark,
                ),
                child: SizedBox.expand(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
