import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m4_mobile/presentation/widgets/keyboard_dismiss_scope.dart';

/// A tap anywhere outside the field being typed in hides the keyboard, on
/// every page (KeyboardDismissScope at the app root). Flutter itself leaves
/// the keyboard up on phones when the screen is touched outside the field.
void main() {
  final first = GlobalKey();
  final second = GlobalKey();
  var submitted = 0;
  var sent = 0;

  Future<void> pump(WidgetTester t) async {
    submitted = 0;
    sent = 0;
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = const Size(411, 900);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        builder: (context, child) => KeyboardDismissScope(child: child!),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: first,
                  decoration: InputDecoration(
                    hintText: 'Enter Email Address',
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.visibility),
                      onPressed: () {},
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                TextField(
                  key: second,
                  decoration: const InputDecoration(hintText: 'Enter Message'),
                ),
                const SizedBox(height: 20),
                const Text('I\'ve read and agree to the Privacy Policy'),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () => submitted++,
                  child: const Text('SUBMIT'),
                ),
                TextFieldTapRegion(
                  child: IconButton(
                    onPressed: () => sent++,
                    icon: const Icon(Icons.send),
                  ),
                ),
                const SizedBox(height: 2000),
              ],
            ),
          ),
        ),
      ),
    );
  }

  bool typingIn(WidgetTester t, GlobalKey field) {
    final editable = find.descendant(
      of: find.byKey(field),
      matching: find.byType(EditableText),
    );
    return t.widget<EditableText>(editable).focusNode.hasFocus;
  }

  Future<void> startTyping(WidgetTester t, GlobalKey field) async {
    await t.tap(find.byKey(field));
    await t.pump();
    expect(typingIn(t, field), isTrue);
    expect(t.testTextInput.isVisible, isTrue);
  }

  testWidgets('a tap on empty space hides the keyboard', (t) async {
    await pump(t);
    await startTyping(t, first);
    await t.tap(find.text('I\'ve read and agree to the Privacy Policy'));
    await t.pump();
    expect(typingIn(t, first), isFalse);
    expect(t.testTextInput.isVisible, isFalse);
  });

  testWidgets('a tap on SUBMIT hides it, and SUBMIT still works', (t) async {
    await pump(t);
    await startTyping(t, second);
    await t.tap(find.text('SUBMIT'));
    await t.pump();
    expect(typingIn(t, second), isFalse);
    expect(t.testTextInput.isVisible, isFalse);
    expect(submitted, 1);
  });

  testWidgets('scrolling keeps the keyboard', (t) async {
    await pump(t);
    await startTyping(t, first);
    await t.drag(find.text('SUBMIT'), const Offset(0, -200));
    await t.pump();
    expect(typingIn(t, first), isTrue);
    expect(t.testTextInput.isVisible, isTrue);
  });

  testWidgets('a small wobble while tapping still counts as a tap', (t) async {
    await pump(t);
    await startTyping(t, first);
    final g = await t.startGesture(
      t.getCenter(find.text('I\'ve read and agree to the Privacy Policy')),
    );
    await g.moveBy(const Offset(3, 2));
    await g.up();
    await t.pump();
    expect(typingIn(t, first), isFalse);
  });

  testWidgets('a tap on another field moves the typing there', (t) async {
    await pump(t);
    await startTyping(t, first);
    await t.tap(find.byKey(second));
    await t.pump();
    expect(typingIn(t, first), isFalse);
    expect(typingIn(t, second), isTrue);
    expect(t.testTextInput.isVisible, isTrue);
  });

  testWidgets('the field\'s own eye button keeps it', (t) async {
    await pump(t);
    await startTyping(t, first);
    await t.tap(find.byIcon(Icons.visibility));
    await t.pump();
    expect(typingIn(t, first), isTrue);
    expect(t.testTextInput.isVisible, isTrue);
  });

  testWidgets('a button marked as part of the field (chat SEND) keeps it', (
    t,
  ) async {
    await pump(t);
    await startTyping(t, second);
    await t.tap(find.byIcon(Icons.send));
    await t.pump();
    expect(sent, 1);
    expect(typingIn(t, second), isTrue);
    expect(t.testTextInput.isVisible, isTrue);
  });

  testWidgets('a mouse click outside lets go at once (as Flutter does)', (
    t,
  ) async {
    await pump(t);
    await startTyping(t, first);
    final g = await t.startGesture(
      t.getCenter(find.text('I\'ve read and agree to the Privacy Policy')),
      kind: PointerDeviceKind.mouse,
    );
    await t.pump();
    expect(typingIn(t, first), isFalse);
    await g.up();
  });

  testWidgets('inside a pop-up: a tap outside its field hides the keyboard', (
    t,
  ) async {
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = const Size(411, 900);
    addTearDown(t.view.reset);
    final field = GlobalKey();
    await t.pumpWidget(
      MaterialApp(
        builder: (context, child) => KeyboardDismissScope(child: child!),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => AlertDialog(
                    title: const Text('UPDATE SECURITY PASSCODE'),
                    content: TextField(key: field),
                  ),
                ),
                child: const Text('OPEN'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('OPEN'));
    await t.pumpAndSettle();
    await startTyping(t, field);
    await t.tap(find.text('UPDATE SECURITY PASSCODE'));
    await t.pump();
    expect(typingIn(t, field), isFalse);
    expect(t.testTextInput.isVisible, isFalse);
    // The pop-up stays open.
    expect(find.text('UPDATE SECURITY PASSCODE'), findsOneWidget);
  });

  test('the app root has it, around every page', () {
    final main = File('lib/main.dart').readAsStringSync();
    final builder = main.indexOf('builder: (context, child) {');
    final scope = main.indexOf('child: KeyboardDismissScope(', builder);
    final frame = main.indexOf('child: TabletFrame(', builder);
    expect(builder, greaterThan(0));
    expect(scope, greaterThan(builder));
    expect(frame, greaterThan(scope));
  });

  test('the support chat SEND button is part of the message box', () {
    final src = File(
      'lib/presentation/screens/support/ticket_detail_screen.dart',
    ).readAsStringSync().replaceAll('\r\n', '\n');
    final region = src.indexOf('TextFieldTapRegion(');
    final send = src.indexOf('onTap: _sending ? null : _handleSend,');
    expect(region, greaterThan(0));
    expect(send, greaterThan(region));
    expect(src.indexOf('child: _PressableScale(', region), lessThan(send));
  });
}
