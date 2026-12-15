import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Keeps the phone's time, signal and battery icons readable over a page:
/// dark on a light [background], white on a dark one. (The system offers only
/// those two; they cannot take a brand colour.)
///
/// A page that does not say keeps whatever the page before it used, so white
/// icons from the green home stayed on over the cream community pages.
class StatusBarIcons extends StatelessWidget {
  const StatusBarIcons({
    super.key,
    required this.background,
    required this.child,
  });

  final Color background;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final brightness = ThemeData.estimateBrightnessForColor(background);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // Status bar only: SystemUiOverlayStyle.dark/.light would also paint the
      // bottom system bar black.
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: brightness == Brightness.light
            ? Brightness.dark
            : Brightness.light,
        statusBarBrightness: brightness,
      ),
      child: child,
    );
  }
}
