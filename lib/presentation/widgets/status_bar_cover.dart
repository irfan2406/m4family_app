import 'package:flutter/material.dart';

/// Paints [color] behind the phone's status bar (the time, notification and
/// battery icons) on top of [child], so a page that scrolls up under it never
/// shows its text behind those icons.
///
/// For a page with no photo at the top: the strip is always there, and it is
/// the page's own colour, so at rest it looks exactly the same. A page that
/// starts with a full-width photo uses HeroStatusBar instead, which only
/// fills the strip in once the photo has scrolled away.
///
/// Wrap the page's body (the part that starts at the very top of the screen).
class StatusBarCover extends StatelessWidget {
  const StatusBarCover({super.key, required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    if (top <= 0) return child;
    return Stack(
      children: [
        child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: top,
          child: IgnorePointer(child: ColoredBox(color: color)),
        ),
      ],
    );
  }
}
