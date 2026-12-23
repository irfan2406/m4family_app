import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:m4_mobile/core/network/trusted_roots.dart';

/// Android 7.0 (e.g. Redmi Note 4) does not trust Let's Encrypt's root, so
/// the app ships it (see [TrustedRoots]). These checks use a trust store that
/// holds nothing but the shipped roots — exactly that phone's situation.
void main() {
  test('both shipped roots are valid certificates', () {
    final context = SecurityContext(withTrustedRoots: false);
    expect(
      () => context
        ..setTrustedCertificatesBytes(ascii.encode(TrustedRoots.isrgRootX1))
        ..setTrustedCertificatesBytes(ascii.encode(TrustedRoots.isrgRootX2)),
      returnsNormally,
    );
  });

  test('install does nothing off Android', () {
    expect(TrustedRoots.install, returnsNormally);
  });

  // Live, read-only check (one GET per server). Run with
  // CHECK_LIVE_TLS=1 flutter test test/trusted_roots_test.dart
  group('our servers open with only the shipped roots', () {
    const hosts = [
      'https://api.mym4family.com/health',
      'https://pub-5a1384bd1cd04b29bc2523807d384a92.r2.dev/',
      'https://m4group.in/',
    ];
    final skip = Platform.environment['CHECK_LIVE_TLS'] == null
        ? 'live network check; set CHECK_LIVE_TLS=1'
        : null;

    Future<int> statusWith(SecurityContext context, String url) async {
      final client = HttpClient(context: context)
        ..connectionTimeout = const Duration(seconds: 20);
      try {
        final request = await client.getUrl(Uri.parse(url));
        final response = await request.close();
        await response.drain<void>();
        return response.statusCode;
      } finally {
        client.close(force: true);
      }
    }

    for (final url in hosts) {
      test('$url fails with no roots (like Android 7.0)', () async {
        await expectLater(
          statusWith(SecurityContext(withTrustedRoots: false), url),
          throwsA(isA<HandshakeException>()),
        );
      }, skip: skip);

      test('$url opens with the shipped roots', () async {
        final context = SecurityContext(withTrustedRoots: false)
          ..setTrustedCertificatesBytes(ascii.encode(TrustedRoots.isrgRootX1))
          ..setTrustedCertificatesBytes(ascii.encode(TrustedRoots.isrgRootX2));
        expect(await statusWith(context, url), inInclusiveRange(200, 499));
      }, skip: skip);
    }
  });
}
