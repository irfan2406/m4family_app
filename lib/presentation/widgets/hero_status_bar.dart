import 'package:flutter/material.dart';
import 'package:m4_mobile/presentation/widgets/status_bar_icons.dart';

/// For a page that starts with a full-width photo (16:9) and scrolls on to a
/// plain page colour: keeps the phone's time and battery icons readable.
///
/// Over the photo they are white. Once the photo has scrolled up behind the
/// status bar they turn dark (on a light page) and a strip of [pageColor]
/// fills in behind them, so text scrolling up does not run under the clock.
/// Before this they stayed white on cream and could hardly be seen.
///
/// Wrap the page's scroll view: only its own (depth 0) scrolling counts.
class HeroStatusBar extends StatefulWidget {
  const HeroStatusBar({
    super.key,
    required this.pageColor,
    required this.child,
    this.heroAspectRatio = 16 / 9,
  });

  final Color pageColor;
  final Widget child;

  /// Width / height of the photo at the top of the page.
  final double heroAspectRatio;

  @override
  State<HeroStatusBar> createState() => _HeroStatusBarState();
}

class _HeroStatusBarState extends State<HeroStatusBar> {
  bool _pastHero = false;

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    return StatusBarIcons(
      background: _pastHero ? widget.pageColor : Colors.black,
      child: Stack(
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.depth != 0) return false;
              final heroHeight =
                  MediaQuery.sizeOf(context).width / widget.heroAspectRatio;
              final past = n.metrics.pixels > heroHeight - topInset;
              if (past != _pastHero) setState(() => _pastHero = past);
              return false;
            },
            child: widget.child,
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: topInset,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: _pastHero ? 1 : 0,
                duration: const Duration(milliseconds: 150),
                child: ColoredBox(color: widget.pageColor),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
