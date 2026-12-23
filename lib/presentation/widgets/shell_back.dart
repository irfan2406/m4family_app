import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m4_mobile/core/utils/toast_timing.dart';

/// What the phone's Back button does on a portal's tab pages — the same in
/// all four portals (guest, customer, partner, investor).
///
/// 1. An open side menu closes first.
/// 2. Then Back returns to the tab the user was on before, most recent
///    first, so a page opened from the menu or the profile goes back to where
///    it was opened from instead of jumping to Home.
/// 3. With nothing left to go back to, it goes to Home.
/// 4. On Home the first press shows "Press back again to exit"; only a second
///    press within [exitWindow] closes the app. (Before, Back on any tab
///    closed the app at once in three of the portals.)
///
/// Pages opened on top of the tabs (a property, a community, a form) are not
/// affected: Back closes them as before, because they are their own pages.
class ShellBackScope extends ConsumerStatefulWidget {
  const ShellBackScope({
    super.key,
    required this.tabProvider,
    required this.drawerOpen,
    required this.child,
    this.homeTab = 0,
    this.fallback,
  });

  /// The portal's tab index (the same provider its bottom bar sets).
  final StateProvider<int> tabProvider;

  /// Whether the side menu is open. While it is, Back is left to Flutter,
  /// which closes the menu.
  final bool drawerOpen;

  final int homeTab;

  /// Where Back goes when no earlier tab is remembered. Defaults to Home.
  final int Function(int current)? fallback;

  final Widget child;

  /// How long the "Press back again to exit" message waits for the second
  /// press. It is on screen for that time, like every toast in the app (1.5 s).
  static const exitWindow = kToastDuration;

  static const exitMessage = 'Press back again to exit';

  /// For a ← arrow drawn by a tab page itself: the same step as the phone's
  /// Back button (without the exit step). Returns false when [context] is not
  /// on a portal's tab page, so the caller can keep its own fallback.
  static bool goBack(BuildContext context) {
    final scope = context.findAncestorStateOfType<_ShellBackScopeState>();
    if (scope == null) return false;
    scope._stepBack();
    return true;
  }

  @override
  ConsumerState<ShellBackScope> createState() => _ShellBackScopeState();
}

class _ShellBackScopeState extends ConsumerState<ShellBackScope> {
  /// Tabs visited before the current one, oldest first; each tab once.
  final List<int> _history = [];

  /// The tab a Back step is moving to, so that move is not recorded as a
  /// new visit.
  int? _backTarget;

  /// Running while "Press back again to exit" waits for the second press.
  Timer? _exitTimer;
  OverlayEntry? _toast;

  @override
  void initState() {
    super.initState();
    ref.listenManual<int>(widget.tabProvider, (previous, next) {
      // Any tab change starts the exit check over.
      if (_exitTimer != null) _cancelExit();
      if (_backTarget == next) {
        _backTarget = null;
        return;
      }
      _backTarget = null;
      if (previous == null || previous == next) return;
      _history
        ..remove(previous)
        ..add(previous)
        ..remove(next);
    });
  }

  @override
  void dispose() {
    _exitTimer?.cancel();
    _toast?.remove();
    super.dispose();
  }

  /// Moves one step back. Returns false when already on Home with nothing
  /// left to go back to.
  bool _stepBack() {
    final current = ref.read(widget.tabProvider);
    while (_history.isNotEmpty && _history.last == current) {
      _history.removeLast();
    }
    final int target;
    if (_history.isNotEmpty) {
      target = _history.removeLast();
    } else if (current != widget.homeTab) {
      final t = widget.fallback?.call(current) ?? widget.homeTab;
      target = t == current ? widget.homeTab : t;
    } else {
      return false;
    }
    _backTarget = target;
    ref.read(widget.tabProvider.notifier).state = target;
    return true;
  }

  void _onBack() {
    if (_stepBack()) return;
    if (_exitTimer?.isActive ?? false) {
      _cancelExit();
      SystemNavigator.pop();
      return;
    }
    _cancelExit();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay != null) {
      final entry = OverlayEntry(builder: (_) => const _ExitToast());
      _toast = entry;
      overlay.insert(entry);
    }
    _exitTimer = Timer(ShellBackScope.exitWindow, _cancelExit);
  }

  /// Stops waiting for the second press and takes the message away.
  void _cancelExit() {
    _exitTimer?.cancel();
    _exitTimer = null;
    _toast?.remove();
    _toast = null;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: widget.drawerOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _onBack();
      },
      child: widget.child,
    );
  }
}

/// The small "Press back again to exit" message above the bottom bar.
class _ExitToast extends StatelessWidget {
  const _ExitToast();

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return Positioned(
      left: 24,
      right: 24,
      bottom: bottom + 112,
      child: IgnorePointer(
        child: Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 180),
            builder: (context, t, child) => Opacity(opacity: t, child: child),
            child: Material(
              color: const Color(0xF20C312B),
              borderRadius: BorderRadius.circular(24),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                child: Text(
                  ShellBackScope.exitMessage,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: const Color(0xFFFAF5ED),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
