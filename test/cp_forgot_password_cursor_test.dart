import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/auth/cp_forgot_password_screen.dart';

const _cream = Color(0xFFF4EFE3);

/// Answers "send reset code" without the network.
class _FakeApiClient extends ApiClient {
  _FakeApiClient() : super(baseUrl: 'http://localhost');

  @override
  Future<Response> forgotPassword(String identifier) async => Response(
    requestOptions: RequestOptions(path: '/api/auth/forgot-password'),
    statusCode: 200,
    data: {'status': true, 'data': <String, dynamic>{}},
  );
}

/// The caret colour and selection-handle colour a field really uses.
({Color cursor, Color? handle, Color? selection}) _caretOf(
  WidgetTester tester,
  Finder field,
) {
  final editable = find.descendant(of: field, matching: find.byType(EditableText));
  final theme = Theme.of(tester.element(editable)).textSelectionTheme;
  return (
    cursor: tester.widget<EditableText>(editable).cursorColor,
    handle: theme.selectionHandleColor,
    selection: theme.selectionColor,
  );
}

void main() {
  testWidgets(
    'CP reset access: every field shows a cream caret and handle on the dark '
    'screen, and the code box being typed in is outlined',
    (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(400, 900);
      addTearDown(tester.view.reset);

      // The app's real light theme: its cursor and handle are dark green,
      // which is what made the caret invisible on this screen.
      expect(M4Theme.lightTheme.textSelectionTheme.cursorColor, isNot(_cream));

      final router = GoRouter(
        initialLocation: '/forgot?from=guest',
        routes: [
          GoRoute(
            path: '/forgot',
            builder: (_, __) => const CpForgotPasswordScreen(),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiClientProvider.overrideWithValue(_FakeApiClient())],
          child: MaterialApp.router(
            theme: M4Theme.lightTheme,
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();

      // Step 1 — RESET ACCESS: the email field.
      final email = find.widgetWithText(TextField, 'Enter Email Address');
      expect(email, findsOneWidget);
      await tester.tap(email);
      await tester.pump();
      await tester.enterText(email, 'partner@example.com');
      await tester.pump();
      var caret = _caretOf(tester, email);
      expect(caret.cursor, _cream);
      expect(caret.handle, _cream);
      expect(caret.selection!.withAlpha(255), _cream);
      expect(caret.selection!.a, lessThan(1));

      // Step 2 — VERIFY CODE: six boxes.
      await tester.tap(find.text('SEND RESET CODE'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('VERIFY CODE'), findsOneWidget);
      final boxes = find.byType(TextField);
      expect(boxes, findsNWidgets(6));

      // Tap the third box (as in the report): it takes focus with a cream
      // caret, and its outline turns bright cream instead of the theme's
      // dark green (which hid it).
      await tester.tap(boxes.at(2));
      await tester.pump();
      final third = tester.widget<TextField>(boxes.at(2));
      expect(third.focusNode!.hasFocus, isTrue);
      caret = _caretOf(tester, boxes.at(2));
      expect(caret.cursor, _cream);
      expect(caret.handle, _cream);
      final focused = third.decoration!.focusedBorder! as OutlineInputBorder;
      expect(focused.borderSide.color, _cream);
      expect(focused.borderSide.width, 2);
      expect(focused.borderRadius, BorderRadius.circular(8));

      // Every box has the cream caret, not only the tapped one.
      for (var i = 0; i < 6; i++) {
        expect(_caretOf(tester, boxes.at(i)).cursor, _cream, reason: 'box $i');
      }

      // Typing still moves along the boxes; fill all six and continue.
      await tester.tap(boxes.at(0));
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.enterText(boxes.at(i), '${i + 1}');
        await tester.pump();
      }
      await tester.tap(find.text('CONTINUE'));
      await tester.pump();

      // Step 3 — NEW PASSWORD: both password fields.
      expect(find.text('NEW PASSWORD'), findsOneWidget);
      for (final label in ['Enter New Password', 'Confirm New Password']) {
        final f = find.widgetWithText(TextField, label);
        await tester.tap(f);
        await tester.pump();
        caret = _caretOf(tester, f);
        expect(caret.cursor, _cream, reason: label);
        expect(caret.handle, _cream, reason: label);
      }

      expect(tester.takeException(), isNull);
    },
  );
}
