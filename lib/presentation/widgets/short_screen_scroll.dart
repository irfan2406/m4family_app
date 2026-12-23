import 'package:flutter/material.dart';

/// A page made of fixed [top] parts (header, title) above a scrolling [body]
/// such as a list.
///
/// On a normal screen this is exactly a [Column] with the body [Expanded], so
/// the top parts stay put. On a screen too short for that — a phone turned
/// sideways, about 300–430 dp tall — the top parts would squeeze the list to
/// nothing or run off the bottom, so there they scroll away with the list
/// instead ([NestedScrollView]).
class ShortScreenScroll extends StatelessWidget {
  const ShortScreenScroll({super.key, required this.top, required this.body});

  /// Below this height (dp) the top parts scroll. Every phone held upright
  /// and every tablet is taller; every phone on its side is shorter.
  static const shortHeight = 480.0;

  final List<Widget> top;

  /// The list (or loading / empty view) under the top parts. A scrolling
  /// body must use the primary scroll controller (no controller of its own)
  /// so it scrolls together with the top parts on short screens.
  final Widget body;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxHeight >= shortHeight) {
          return Column(
            children: [
              ...top,
              Expanded(child: body),
            ],
          );
        }
        return NestedScrollView(
          headerSliverBuilder: (context, _) => [
            SliverToBoxAdapter(
              child: Column(mainAxisSize: MainAxisSize.min, children: top),
            ),
          ],
          body: body,
        );
      },
    );
  }
}
