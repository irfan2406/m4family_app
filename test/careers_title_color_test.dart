import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/about/about_screen.dart';
import 'package:m4_mobile/presentation/screens/careers/careers_screen.dart';

/// Every request fails at once: only the top bars are looked at here.
class _OfflineApiClient extends ApiClient {
  _OfflineApiClient() : super(baseUrl: 'http://api.example.com') {
    dio.interceptors.insert(
      0,
      InterceptorsWrapper(
        onRequest: (options, handler) =>
            handler.reject(DioException(requestOptions: options)),
      ),
    );
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('the CAREERS title is the dark green of WHO WE ARE', (
    tester,
  ) async {
    Future<Color?> titleColor(Widget page, String title) async {
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey(title),
          overrides: [apiClientProvider.overrideWithValue(_OfflineApiClient())],
          child: MaterialApp(theme: M4Theme.lightTheme, home: page),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      return tester.widget<Text>(find.text(title)).style?.color;
    }

    final careers = await titleColor(
      const CareersScreen(embedded: true),
      'CAREERS',
    );
    expect(careers, const Color(0xFF0C312B));
    expect(
      careers,
      await titleColor(const AboutScreen(embedded: true), 'WHO WE ARE'),
    );
    // Close the pages so their timers end with the test.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });
}
