import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_login_screen.dart';

/// Investor login > REGISTERED EMAIL.
///
/// A pasted address wider than the box scrolled to the cursor at its end, so
/// the start of the email was hidden. The text now shrinks to fit. One too long
/// even for that stays on one line (it used to wrap onto a second line, seen
/// on a Redmi Note 4): it scrolls while typed and shows its start again once
/// the box is left.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  final email = find.byType(TextField).first;
  final password = find.byType(TextField).last;

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> open(WidgetTester t, {double width = 411}) async {
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = Size(width, 914);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(
            ApiClient(baseUrl: 'http://localhost'),
          ),
        ],
        child: MaterialApp(
          theme: M4Theme.lightTheme,
          home: const InvestorLoginScreen(),
        ),
      ),
    );
    await settle(t);
    t.takeException(); // landing page rows, in the wide test font
    await t.tap(find.byType(FilledButton));
    await settle(t);
    t.takeException();
  }

  RenderEditable editable(WidgetTester t) => t.allRenderObjects
      .whereType<RenderEditable>()
      .firstWhere((e) => !e.obscureText);

  double fontSize(WidgetTester t) =>
      t.widget<EditableText>(find.byType(EditableText).first).style.fontSize ??
      0;

  /// The test font draws every letter as a full square, about twice as wide as
  /// a real one, so these stand for real addresses of twice the length.
  void expectWholeTextVisible(WidgetTester t, String text) {
    final e = editable(t);
    expect(e.text!.toPlainText(), text);
    expect(e.offset.pixels, 0, reason: 'nothing scrolled out of view');
    final box = Offset.zero & e.size;
    for (final i in [0, text.length]) {
      final caret = e.getLocalRectForCaret(TextPosition(offset: i));
      expect(box.inflate(1).contains(caret.center), isTrue, reason: 'at $i');
    }
  }

  testWidgets('a short email keeps the normal size', (t) async {
    await open(t);
    await t.enterText(email, 'a@b.com');
    await settle(t);
    expect(fontSize(t), 17);
    expectWholeTextVisible(t, 'a@b.com');
  });

  testWidgets('a long email shrinks: all visible, box unchanged', (t) async {
    await open(t);
    final before = t.getSize(email);
    const text = 'longname01@m.com';
    await t.enterText(email, text);
    await settle(t);
    expect(fontSize(t), inExclusiveRange(13, 17));
    expectWholeTextVisible(t, text);
    expect(t.getSize(email), before);
    // Cleared: back to the normal size.
    await t.enterText(email, '');
    await settle(t);
    expect(fontSize(t), 17);
    expect(t.getSize(email), before);
  });

  for (final width in [320.0, 360.0, 411.0]) {
    testWidgets('a very long email stays on one line ($width)', (t) async {
      await open(t, width: width);
      final before = t.getSize(email);
      const text = 'a.very.long.firstname.and.surname01@some-company.co.in';
      await t.enterText(email, text);
      await settle(t);
      expect(fontSize(t), 13);
      final lineTops = editable(t)
          .getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: text.length),
          )
          .map((b) => b.top.round())
          .toSet();
      expect(lineTops, hasLength(1), reason: 'one line, never two');
      expect(t.getSize(email), before);
      // While typing, the end (with the cursor) is in view...
      expect(editable(t).offset.pixels, greaterThan(0));
      // ...and leaving the box brings the start back.
      FocusManager.instance.primaryFocus?.unfocus();
      await settle(t);
      expect(editable(t).offset.pixels, 0);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('a real paste: cursor at the end, all visible', (t) async {
    const text = 'longname01@m.com';
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async =>
          call.method == 'Clipboard.getData' ? {'text': ' $text\n'} : null,
    );
    addTearDown(
      () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await open(t);
    await t.tap(email);
    await settle(t);
    final state = t.state<EditableTextState>(find.byType(EditableText).first);
    await state.pasteText(SelectionChangedCause.toolbar);
    await settle(t);
    expectWholeTextVisible(t, text); // the copied space and line break go
    expect(state.textEditingValue.selection.baseOffset, text.length);
    expect(state.widget.focusNode.hasFocus, isTrue);
  });

  testWidgets('keyboard type and the password field are unchanged', (t) async {
    await open(t);
    final fields = t.widgetList<TextField>(find.byType(TextField)).toList();
    expect(fields.first.keyboardType, TextInputType.emailAddress);
    expect(fields.first.maxLines, 1);
    expect(fields.last.obscureText, isTrue);
    expect(fields.last.maxLines, 1);
    expect(t.getSize(email), t.getSize(password));
  });
}
