import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/auth/cp_forgot_password_screen.dart';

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

/// The code typed for the first email used to stay in the boxes after going
/// back and asking for a code for another one.
void main() {
  testWidgets('a new reset code starts with empty boxes', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(400, 900);
    addTearDown(tester.view.reset);
    final api = _FakeApiClient();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: MaterialApp.router(
          theme: M4Theme.lightTheme,
          routerConfig: GoRouter(
            initialLocation: '/forgot',
            routes: [
              GoRoute(
                path: '/forgot',
                builder: (_, _) => const CpForgotPasswordScreen(),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> send(String email) async {
      await tester.enterText(find.byType(TextField), email);
      await tester.tap(find.text('SEND RESET CODE'));
      await settle();
    }

    Future<void> back() async {
      await tester.tap(find.byIcon(LucideIcons.chevronLeft).first);
      await settle();
    }

    final fields = find.byType(TextField);
    String boxes() => tester
        .widgetList<TextField>(fields)
        .map((f) => f.controller!.text)
        .join();

    await send('wrong@example.com');
    expect(find.text('VERIFY CODE'), findsOneWidget);
    for (var i = 0; i < 6; i++) {
      await tester.enterText(fields.at(i), '${i + 1}');
      await tester.pump();
    }
    expect(boxes(), '123456');

    // Going on to the password and back keeps the code: it is still valid.
    await tester.tap(find.text('CONTINUE'));
    await settle();
    expect(find.text('NEW PASSWORD'), findsOneWidget);
    await back();
    expect(boxes(), '123456');

    await back();
    await send('right@example.com');
    expect(find.text('VERIFY CODE'), findsOneWidget);
    expect(fields, findsNWidgets(6));
    expect(boxes(), '');
    expect(tester.takeException(), isNull);
  });
}
