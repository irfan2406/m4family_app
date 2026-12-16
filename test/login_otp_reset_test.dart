import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/auth/login_screen.dart';

/// Signing in with a wrong number, going BACK and entering the right one used
/// to open FINAL CHECK with the first number's code still in the boxes.
class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://api.example.com');

  int sent = 0;
  bool failSend = false;

  DioException _fail(String path) => DioException(
    requestOptions: RequestOptions(path: path),
    type: DioExceptionType.badResponse,
  );

  @override
  Future<Response> sendOtp(String identifier, String role) async {
    if (failSend) throw _fail('/api/auth/send-otp');
    sent++;
    return Response(
      requestOptions: RequestOptions(path: '/api/auth/send-otp'),
      statusCode: 200,
      data: {
        'status': true,
        'data': {'devOtp': '$sent' * 6},
      },
    );
  }

  @override
  Future<Response> verifyOtp(
    String identifier,
    String code,
    String role,
  ) async => throw _fail('/api/auth/verify-otp');
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.tap(find.text(label));
    await settle(tester);
  }

  /// What the six boxes show.
  String boxes(WidgetTester tester) => tester
      .widgetList<TextField>(find.byType(TextField))
      .map((f) => f.controller!.text)
      .join();

  for (final role in ['CUSTOMER', 'INVESTOR']) {
    Future<_FakeApi> open(WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      // Wide enough for the test font, which is wider than the real one.
      tester.view.physicalSize = const Size(600, 914);
      addTearDown(tester.view.reset);
      final api = _FakeApi();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiClientProvider.overrideWithValue(api)],
          child: MaterialApp(
            home: LoginScreen(initialStep: 1, initialRole: role),
          ),
        ),
      );
      await settle(tester);
      await tester.enterText(find.byType(TextField), '9000000001');
      await tap(tester, 'REQUEST TOKEN');
      expect(find.text('FINAL CHECK'), findsOneWidget);
      return api;
    }

    testWidgets('$role: a new number starts with empty boxes', (tester) async {
      await open(tester);
      await tap(tester, 'AUTO-FILL');
      expect(boxes(tester), '111111');
      // A refused code stays, so a mistyped digit can be corrected.
      await tap(tester, 'AUTHENTICATE TOKEN');
      expect(boxes(tester), '111111');

      await tap(tester, 'BACK');
      await tester.enterText(find.byType(TextField), '9000000002');
      await tap(tester, 'REQUEST TOKEN');
      expect(find.textContaining('9000000002'), findsOneWidget);
      expect(boxes(tester), '');

      await tap(tester, 'AUTO-FILL');
      expect(boxes(tester), '222222');
    });

    testWidgets(
      '$role: RESEND CODE empties the boxes and starts at the first',
      (tester) async {
        final api = await open(tester);
        final fields = find.byType(TextField);
        for (var i = 0; i < 6; i++) {
          await tester.enterText(fields.at(i), '9');
          await tester.pump();
        }
        expect(boxes(tester), '999999');

        // No new code came, so the typed one is kept.
        api.failSend = true;
        await tap(tester, 'RESEND CODE');
        expect(boxes(tester), '999999');

        api.failSend = false;
        await tap(tester, 'RESEND CODE');
        expect(boxes(tester), '');
        expect(
          tester.widget<TextField>(fields.first).focusNode!.hasFocus,
          isTrue,
        );
      },
    );
  }
}
