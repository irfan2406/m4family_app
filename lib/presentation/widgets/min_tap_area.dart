import 'package:flutter/material.dart';

/// The smallest area a finger can hit reliably: Android asks for 48 × 48 dp
/// (Apple 44). Icon buttons drawn smaller than this stay the same size on
/// screen; only the invisible tap area around them grows.
const double kMinTapSize = 48;

/// Wraps a small button drawing so the area that reacts to a tap is at least
/// [kMinTapSize] in both directions, centred on the drawing, which keeps its
/// own size. Gives the button a screen-reader name too when [label] is set.
class MinTapArea extends StatelessWidget {
  const MinTapArea({
    super.key,
    required this.onTap,
    required this.child,
    this.label,
    this.minSize = kMinTapSize,
  });

  final VoidCallback? onTap;
  final Widget child;

  /// What a screen reader says for this button ("Back", "Copy code").
  final String? label;

  final double minSize;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: minSize, minHeight: minSize),
          child: Center(widthFactor: 1, heightFactor: 1, child: child),
        ),
      ),
    );
  }
}
