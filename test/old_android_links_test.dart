import 'package:flutter_test/flutter_test.dart';
import 'package:m4_mobile/core/network/old_android_links.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

/// Records what reaches the real url_launcher.
class _FakeLauncher extends UrlLauncherPlatform {
  final launched = <(String, PreferredLaunchMode)>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launched.add((url, options.mode));
    return true;
  }
}

void main() {
  group('isOurs', () {
    for (final url in [
      'https://api.mym4family.com/uploads/media/a.pdf',
      'https://mym4family.com/privacy',
      'https://www.mym4family.com/',
      'https://pub-5a1384bd1cd04b29bc2523807d384a92.r2.dev/x.jpg',
      'https://m4group.in/',
      'http://www.m4group.in/about',
    ]) {
      test('ours: $url', () {
        expect(OldAndroidLinks.isOurs(Uri.parse(url)), isTrue);
      });
    }
    for (final url in [
      'tel:+911234567890',
      'mailto:a@b.c',
      'https://wa.me/911234567890',
      'https://www.youtube.com/watch?v=x',
      'https://maps.google.com/?q=Mazgaon',
      'https://notmym4family.com/',
      'https://mym4family.com.evil.example/',
    ]) {
      test('not ours: $url', () {
        expect(OldAndroidLinks.isOurs(Uri.parse(url)), isFalse);
      });
    }
  });

  test('documentType', () {
    String? type(String url) => OldAndroidLinks.documentType(Uri.parse(url));
    expect(
      type('https://api.mym4family.com/a/Brochure.PDF'),
      'application/pdf',
    );
    expect(type('https://x.r2.dev/r.xlsx?sig=1'), contains('spreadsheetml'));
    expect(type('https://x.r2.dev/photo.jpg'), isNull);
    expect(type('https://mym4family.com/projects'), isNull);
    expect(type('https://mym4family.com/v1.2/page'), isNull);
  });

  group('launchUrl', () {
    late _FakeLauncher inner;
    late OldAndroidLinks links;
    setUp(() {
      inner = _FakeLauncher();
      links = OldAndroidLinks.wrap(inner);
    });

    test('other links go through unchanged', () async {
      const options = LaunchOptions(
        mode: PreferredLaunchMode.externalApplication,
      );
      for (final url in [
        'tel:+911234567890',
        'https://wa.me/911234567890',
        'https://www.youtube.com/watch?v=x',
      ]) {
        await links.launchUrl(url, options);
      }
      expect(inner.launched, [
        ('tel:+911234567890', PreferredLaunchMode.externalApplication),
        ('https://wa.me/911234567890', PreferredLaunchMode.externalApplication),
        (
          'https://www.youtube.com/watch?v=x',
          PreferredLaunchMode.externalApplication,
        ),
      ]);
    });

    test('our pages and pictures open in the in-app web view', () async {
      const options = LaunchOptions(
        mode: PreferredLaunchMode.externalApplication,
      );
      await links.launchUrl('https://mym4family.com/privacy', options);
      await links.launchUrl('https://x.r2.dev/photo.jpg', options);
      expect(inner.launched, [
        ('https://mym4family.com/privacy', PreferredLaunchMode.inAppWebView),
        ('https://x.r2.dev/photo.jpg', PreferredLaunchMode.inAppWebView),
      ]);
    });
  });
}
