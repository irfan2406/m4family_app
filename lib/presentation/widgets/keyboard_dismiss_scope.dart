import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// A tap anywhere outside the field being typed in hides the keyboard, on
/// every page of every portal (forms, pop-ups, bottom panels).
///
/// Flutter leaves the keyboard up on Android and iPhone when the screen is
/// touched outside the field (it only lets go of the field for a mouse), so
/// after filling a form the keyboard stayed over the page until the phone's
/// Back button was pressed.
///
/// What counts:
/// * A tap — finger down and up without moving — outside the field: the
///   keyboard goes away. A tap on a button (SUBMIT, a checkbox, a date or
///   dropdown field, the menu) hides it too, and the button still works.
/// * Scrolling (the finger moves) keeps the keyboard, so a long form can be
///   moved while typing.
/// * A tap on another field moves the typing there, as before; a tap on the
///   field's own buttons (eye, clear) or its text menu keeps it.
/// * Anything wrapped in [TextFieldTapRegion] counts as part of the field —
///   the support chat's SEND button, so the keyboard stays up between
///   messages.
class KeyboardDismissScope extends StatelessWidget {
  const KeyboardDismissScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Actions(
      actions: <Type, Action<Intent>>{
        EditableTextTapOutsideIntent: _HideKeyboardOnTapOutside(),
      },
      child: child,
    );
  }
}

/// Replaces Flutter's default for a touch outside the focused field.
class _HideKeyboardOnTapOutside
    extends ContextAction<EditableTextTapOutsideIntent> {
  @override
  void invoke(EditableTextTapOutsideIntent intent, [BuildContext? context]) {
    final down = intent.pointerDownEvent;
    if (down.kind != PointerDeviceKind.touch) {
      // Mouse or stylus: let go at once, as Flutter itself does.
      intent.focusNode.unfocus();
      return;
    }
    _watchForTap(down, intent.focusNode);
  }

  /// Follows this one finger: lifted without moving = a tap → hide the
  /// keyboard; moved past the touch slop = a scroll → leave it.
  static void _watchForTap(PointerDownEvent down, FocusNode node) {
    final router = GestureBinding.instance.pointerRouter;
    late final PointerRoute route;
    route = (PointerEvent event) {
      if (event is PointerMoveEvent) {
        if ((event.position - down.position).distance > kTouchSlop) {
          router.removeRoute(down.pointer, route);
        }
      } else if (event is PointerUpEvent) {
        router.removeRoute(down.pointer, route);
        if (node.hasFocus) node.unfocus();
      } else if (event is PointerCancelEvent) {
        router.removeRoute(down.pointer, route);
      }
    };
    router.addRoute(down.pointer, route);
  }
}
