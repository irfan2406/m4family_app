import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/auth/login_screen.dart';

/// REQUEST TOKEN and BACK felt laggy: the two steps were drawn over each other,
/// the phone step sat 38 too low and snapped back when the change ended, and
/// the keyboard only closed after it, moving the page once more.
class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://api.example.com');

  @override
  Future<Response> sendOtp(String identifier, String role) async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    return Response(
      requestOptions: RequestOptions(path: '/api/auth/send-otp'),
      statusCode: 200,
      data: {
        'status': true,
        'data': {'devOtp': '111111'},
      },
    );
  }
}

Color? buttonColour(WidgetTester tester) => tester
    .widget<Material>(
      find
          .descendant(
            of: find.byType(ElevatedButton),
            matching: find.byType(Material),
          )
          .first,
    )
    .color;

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  final phoneTitle = find.text('PHONE GATEWAY');
  final otpTitle = find.text('FINAL CHECK');

  testWidgets('the steps change without jumping, overlapping or a late '
      'keyboard', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    // Wide enough for the test font, which is wider than the real one.
    tester.view.physicalSize = const Size(600, 914);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_FakeApi())],
        child: const MaterialApp(home: LoginScreen(initialStep: 1)),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    final phoneTop = tester.getTopLeft(phoneTitle).dy;
    final logoTop = tester.getTopLeft(find.byType(Image)).dy;

    double opacity(Finder title) => title.evaluate().isEmpty
        ? 0
        : tester
              .widget<FadeTransition>(
                find
                    .ancestor(of: title, matching: find.byType(FadeTransition))
                    .first,
              )
              .opacity
              .value;

    /// Every frame of one change.
    Future<void> watch({required Finder to}) async {
      final tops = {phoneTitle: <double>{}, otpTitle: <double>{}};
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 10));
        expect(tester.getTopLeft(find.byType(Image)).dy, logoTop);
        expect(
          opacity(phoneTitle) > 0.01 && opacity(otpTitle) > 0.01,
          isFalse,
          reason: 'both steps visible at ${i * 10} ms',
        );
        for (final title in tops.keys) {
          if (title.evaluate().isNotEmpty) {
            tops[title]!.add(tester.getTopLeft(title).dy);
          }
        }
      }
      for (final seen in tops.values) {
        expect(seen.length, lessThanOrEqualTo(1), reason: 'moved: $seen');
      }
      expect(to, findsOneWidget);
      expect(opacity(to), 1);
    }

    await tester.enterText(find.byType(TextField), '9000000001');
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.tap(find.text('REQUEST TOKEN'));
    await tester.pump();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    // The button stays white with its spinner while the code is requested; it
    // used to take the page's own colour and disappear.
    await tester.pump(const Duration(milliseconds: 300));
    expect(buttonColour(tester), Colors.white);
    await tester.pump(const Duration(milliseconds: 190));
    await watch(to: otpTitle);
    await tester.pump(const Duration(seconds: 1));

    await tester.showKeyboard(find.byType(TextField).first);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.tap(find.text('BACK'));
    await tester.pump();
    // The code card fades with its step instead of vanishing first.
    await tester.pump(const Duration(milliseconds: 10));
    final card = find.text('111111');
    expect(
      tester
          .widgetList<FadeTransition>(
            find.ancestor(of: card, matching: find.byType(FadeTransition)),
          )
          .map((fade) => fade.opacity.value),
      everyElement(greaterThan(0.8)),
    );
    expect(tester.testTextInput.isVisible, isFalse);
    await watch(to: phoneTitle);
    expect(tester.getTopLeft(phoneTitle).dy, phoneTop);
    // The number is still there to correct.
    expect(find.text('9000000001'), findsOneWidget);
    expect(find.text('M4 FAMILY SECURE ACCESS'), findsOneWidget);
  });

  testWidgets('a scrolled page glides back while the keyboard closes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(600, 914);
    tester.view.viewInsets = const FakeViewPadding(bottom: 400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_FakeApi())],
        child: const MaterialApp(home: LoginScreen(initialStep: 1)),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(find.byType(TextField), '9000000001');
    final position = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(SingleChildScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    final start = position.pixels;
    expect(start, greaterThan(40));
    await tester.tap(find.text('REQUEST TOKEN'));
    await tester.pump();
    var last = start;
    for (var i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(last - position.pixels, lessThan(start * 0.4));
      last = position.pixels;
    }
    expect(position.pixels, 0);
    // Android resizes the page only now; nothing is left to snap.
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pump();
    expect(position.pixels, 0);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  });
}
