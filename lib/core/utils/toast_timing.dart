import 'dart:async';

import 'package:flutter/material.dart';

/// How long every toast in the app is on screen, from the moment it starts to
/// appear until it has faded away. It goes away by itself, never left on
/// screen.
const Duration kToastDuration = Duration(milliseconds: 1500);

/// A toast with a button ("Saved · OPEN" after a download on an iPhone or an
/// Android 7 phone) needs time to be tapped, so it is on screen a little
/// longer. It still goes away by itself: Flutter otherwise keeps a toast with
/// a button on screen until the button is tapped.
const Duration kToastWithButtonDuration = Duration(seconds: 3);

/// How long an overlay toast takes to fade in, and to fade out.
const Duration kToastFade = Duration(milliseconds: 200);

/// A SnackBar slides in and out in 250 ms each (Flutter's own timing), and
/// its `duration` is only the time in between, so the time in between is the
/// total minus both.
const Duration _snackBarSlide = Duration(milliseconds: 250);

/// [snackBar] with the app's timing: on screen for [kToastDuration] in all
/// (or [kToastWithButtonDuration] when it has a button), then gone by itself.
/// Every other setting of [snackBar] is kept.
SnackBar timedSnackBar(SnackBar snackBar) => SnackBar(
  key: snackBar.key,
  content: snackBar.content,
  backgroundColor: snackBar.backgroundColor,
  elevation: snackBar.elevation,
  margin: snackBar.margin,
  padding: snackBar.padding,
  width: snackBar.width,
  shape: snackBar.shape,
  hitTestBehavior: snackBar.hitTestBehavior,
  behavior: snackBar.behavior,
  action: snackBar.action,
  actionOverflowThreshold: snackBar.actionOverflowThreshold,
  showCloseIcon: snackBar.showCloseIcon,
  closeIconColor: snackBar.closeIconColor,
  duration:
      (snackBar.action == null ? kToastDuration : kToastWithButtonDuration) -
      _snackBarSlide * 2,
  persist: false,
  animation: snackBar.animation,
  onVisible: snackBar.onVisible,
  dismissDirection: snackBar.dismissDirection,
  clipBehavior: snackBar.clipBehavior,
);

/// The app's root [ScaffoldMessenger]: every SnackBar shown anywhere in the
/// app passes through [timedSnackBar], so the screens keep calling
/// `ScaffoldMessenger.of(context).showSnackBar(...)` as before and none of
/// them can leave a toast on screen (a `duration` set on a SnackBar is
/// replaced).
class M4ScaffoldMessenger extends ScaffoldMessenger {
  const M4ScaffoldMessenger({super.key, required super.child});

  @override
  ScaffoldMessengerState createState() => _M4ScaffoldMessengerState();
}

class _M4ScaffoldMessengerState extends ScaffoldMessengerState {
  @override
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showSnackBar(
    SnackBar snackBar, {
    AnimationStyle? snackBarAnimationStyle,
  }) => super.showSnackBar(
    timedSnackBar(snackBar),
    snackBarAnimationStyle: snackBarAnimationStyle,
  );
}

/// Shows [card] in the root overlay (above sheets and dialogs) for
/// [kToastDuration]: it fades in, stays, then fades out and is removed.
/// [place] puts it on screen and must return a [Positioned] around the child
/// it is given, e.g. `(ctx, child) => Positioned(top: 16, child: child)`.
void showOverlayToast(
  BuildContext context, {
  required Widget card,
  required Widget Function(BuildContext context, Widget child) place,
}) {
  final overlay = Overlay.of(context, rootOverlay: true);
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _FadingToast(
      place: place,
      card: card,
      onDone: () {
        if (entry.mounted) entry.remove();
      },
    ),
  );
  overlay.insert(entry);
}

class _FadingToast extends StatefulWidget {
  const _FadingToast({
    required this.place,
    required this.card,
    required this.onDone,
  });

  final Widget Function(BuildContext context, Widget child) place;
  final Widget card;
  final VoidCallback onDone;

  @override
  State<_FadingToast> createState() => _FadingToastState();
}

class _FadingToastState extends State<_FadingToast>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: kToastFade,
  )..forward();
  Timer? _hold;

  @override
  void initState() {
    super.initState();
    // Fade out so that it is gone at kToastDuration.
    _hold = Timer(kToastDuration - kToastFade, () {
      if (!mounted) return;
      _fade.reverse().whenComplete(widget.onDone);
    });
  }

  @override
  void dispose() {
    _hold?.cancel();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.place(
    context,
    IgnorePointer(
      child: FadeTransition(opacity: _fade, child: widget.card),
    ),
  );
}
