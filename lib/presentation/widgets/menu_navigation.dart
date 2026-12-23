import 'package:flutter/material.dart';

/// Closes the side menu and every page opened on top of the main tabs, so the
/// tab a menu item has just picked is actually on screen.
///
/// The menu also opens on pages laid over the tabs (Blog, Bookings,
/// Communities, Media…). Picking a tab there used to change it out of sight,
/// under that page, so Home / Profile / Properties / Support Hub / Enquiry
/// looked dead. Call it after setting the tab.
void closeMenuAndPagesAbove(BuildContext context) {
  final nav = Navigator.of(context);
  nav.pop(); // the menu
  nav.popUntil((route) => route.isFirst);
}

/// A page's own side menu, or none when the page is showing as a tab of a
/// portal's main screen, which has the menu already.
///
/// A tab's own menu opened inside the tab, underneath the floating bottom bar
/// (LOG OUT hidden behind it). Without it the ☰ button opens the main
/// screen's menu: full height, over the bar, as on Home.
Widget? menuUnlessTab(BuildContext context, Widget menu) {
  final mainScreen = Scaffold.maybeOf(context);
  return mainScreen != null && mainScreen.hasDrawer ? null : menu;
}
