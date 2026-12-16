import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/auth/cp_forgot_password_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_login_screen.dart';

/// Answers only when the test says so.
class _SlowApi extends ApiClient {
  _SlowApi() : super(baseUrl: 'http://localhost');

  Completer<Response>? waiting;

  Future<Response> _wait() => (waiting = Completer<Response>()).future;

  void answer({required bool ok}) => waiting!.complete(
    Response(
      requestOptions: RequestOptions(path: '/'),
      statusCode: 200,
      data: {'status': ok, 'message': 'Refused', 'data': <String, dynamic>{}},
    ),
  );

  @override
  Future<Response> forgotPassword(String identifier) => _wait();

  @override
  Future<Response> resetPassword({
    required String identifier,
    required String token,
    required String newPassword,
  }) => _wait();

  @override
  Future<Response> investorLogin(String identifier, String password) => _wait();
}

/// While the server answers, the button is off. Its default off colour is the
/// deep green of these pages, so the button and its spinner disappeared and
/// the page looked frozen.
void main() {
  const cream = Color(0xFFF4EFE3);
  const deepGreen = Color(0xFF0C312B);
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<_SlowApi> open(WidgetTester t, Widget page) async {
    t.view.devicePixelRatio = 1.0;
    // Wide enough for the test font, which is wider than the real one.
    t.view.physicalSize = const Size(600, 1000);
    addTearDown(t.view.reset);
    final api = _SlowApi();
    await t.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: MaterialApp.router(
          theme: M4Theme.lightTheme,
          routerConfig: GoRouter(
            routes: [GoRoute(path: '/', builder: (_, _) => page)],
          ),
        ),
      ),
    );
    await settle(t);
    return api;
  }

  void expectVisibleWhileWaiting(WidgetTester t) {
    final button = find.byType(FilledButton);
    expect(t.widget<FilledButton>(button).onPressed, isNull);
    final material = t.widget<Material>(
      find.descendant(of: button, matching: find.byType(Material)).first,
    );
    expect(material.color, cream);
    // Only the investor button keeps a word next to its spinner.
    if (find
        .descendant(of: button, matching: find.byType(Text))
        .evaluate()
        .isNotEmpty) {
      expect(material.textStyle?.color, deepGreen);
    }
    expect(
      find.descendant(
        of: button,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
  }

  testWidgets('partner forgot password: send code and update password', (
    t,
  ) async {
    final api = await open(t, const CpForgotPasswordScreen());
    final fields = find.byType(TextField);
    await t.enterText(fields, 'someone@example.com');
    await t.tap(find.text('SEND RESET CODE'));
    await settle(t);
    expectVisibleWhileWaiting(t);
    api.answer(ok: true);
    await settle(t);

    for (var i = 0; i < 6; i++) {
      await t.enterText(fields.at(i), '${i + 1}');
      await t.pump();
    }
    await t.tap(find.text('CONTINUE'));
    await settle(t);
    await t.enterText(fields.at(0), 'Example@123');
    await t.enterText(fields.at(1), 'Example@123');
    await t.tap(find.text('UPDATE PASSWORD'));
    await settle(t);
    expectVisibleWhileWaiting(t);
    api.answer(ok: false);
    await settle(t);
    expect(find.text('UPDATE PASSWORD'), findsOneWidget);
  });

  testWidgets('investor login', (t) async {
    final api = await open(t, const InvestorLoginScreen());
    await t.tap(find.byType(FilledButton));
    await settle(t);
    await t.enterText(find.byType(TextField).first, 'someone@example.com');
    await t.enterText(find.byType(TextField).last, 'Example@123');
    await t.tap(find.text('LOGIN'));
    await settle(t);
    expect(find.text('AUTHENTICATING'), findsOneWidget);
    expectVisibleWhileWaiting(t);
    api.answer(ok: false);
    await settle(t);
    expect(find.text('LOGIN'), findsOneWidget);
  });
}
