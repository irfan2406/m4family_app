import 'package:flutter_test/flutter_test.dart';
import 'package:m4_mobile/core/utils/support_handlers.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

/// The WhatsApp and Call buttons (Support Hub, the side menus of all four
/// portals, Elite CP Connect, Investor CP) use the numbers the admin saved in
/// Settings (GET /api/config), not numbers fixed in the app (Dec 24, 2026).
/// Call = `contact_phone` (the backend's rule: same as Contact Us), else the
/// website's `SUPPORT_PHONE`; WhatsApp = the website's `SUPPORT_WHATSAPP`.
/// With nothing saved, or no answer from the server, the old numbers stay.
class _FakeLauncher extends UrlLauncherPlatform {
  final launched = <String>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launched.add(url);
    return true;
  }
}

Map<String, dynamic> _config(Map<String, dynamic> data) => {
  'status': true,
  'data': data,
};

void main() {
  late _FakeLauncher launcher;
  var reads = 0;

  setUp(() {
    launcher = _FakeLauncher();
    UrlLauncherPlatform.instance = launcher;
    reads = 0;
    SupportHandlers.forgetAdminContacts();
    SupportHandlers.readAdminConfig = null;
  });
  tearDown(() {
    SupportHandlers.forgetAdminContacts();
    SupportHandlers.readAdminConfig = null;
  });

  void serve(Object? Function() answer) {
    SupportHandlers.readAdminConfig = () async {
      reads++;
      final a = answer();
      if (a is Exception) throw a;
      return a;
    };
  }

  group('reading the admin settings', () {
    test("Call: the admin's contact_phone, spaces removed", () {
      final c = SupportContacts.fromConfig(
        _config({'contact_phone': '+91 99308 50993'}),
      );
      expect(c.phone, '+919930850993');
      expect(c.whatsapp, SupportHandlers.whatsappNumber);
    });

    test("the website's SUPPORT_PHONE / SUPPORT_WHATSAPP keys", () {
      final c = SupportContacts.fromConfig(
        _config({
          'SUPPORT_PHONE': '+91 22 4601 8844',
          'SUPPORT_WHATSAPP': '+91 98200 11223',
        }),
      );
      expect(c.phone, '+912246018844');
      expect(c.whatsapp, '919820011223');
    });

    test('contact_phone wins over SUPPORT_PHONE', () {
      final c = SupportContacts.fromConfig(
        _config({'contact_phone': '9930850993', 'SUPPORT_PHONE': '+911111111'}),
      );
      expect(c.phone, '9930850993');
    });

    test('a 10-digit WhatsApp number gets the 91 country code', () {
      final c = SupportContacts.fromConfig(
        _config({'SUPPORT_WHATSAPP': '98200 11223'}),
      );
      expect(c.whatsapp, '919820011223');
    });

    test('empty or unusable values keep the built-in numbers', () {
      for (final data in <Map<String, dynamic>>[
        {},
        {'contact_phone': '', 'SUPPORT_WHATSAPP': '   '},
        {'contact_phone': 'call us', 'SUPPORT_WHATSAPP': '123'},
      ]) {
        final c = SupportContacts.fromConfig(_config(data));
        expect(c.phone, SupportHandlers.supportPhone, reason: '$data');
        expect(c.whatsapp, SupportHandlers.whatsappNumber, reason: '$data');
      }
      expect(SupportContacts.fromConfig(null).phone, '+919930850993');
      expect(SupportContacts.fromConfig('x').whatsapp, '919930850992');
    });
  });

  group('the buttons', () {
    test("Call and WhatsApp dial the admin's numbers", () async {
      serve(
        () => _config({
          'contact_phone': '+91 22 4601 8844',
          'SUPPORT_WHATSAPP': '919820011223',
        }),
      );
      await SupportHandlers.launchCall();
      await SupportHandlers.launchWhatsApp();
      expect(launcher.launched, [
        'tel:+912246018844',
        'https://api.whatsapp.com/send?phone=919820011223',
      ]);
      expect(reads, 1, reason: 'read once, then kept');
    });

    test('an admin change is read again on the next tap', () async {
      var phone = '+91 22 4601 8844';
      serve(() => _config({'contact_phone': phone}));
      await SupportHandlers.launchCall();
      phone = '+91 99308 50993';
      // Live sync saw the admin save the settings.
      SupportHandlers.forgetAdminContacts();
      await SupportHandlers.launchCall();
      expect(launcher.launched, ['tel:+912246018844', 'tel:+919930850993']);
    });

    test(
      'no answer: the built-in numbers, and the next tap asks again',
      () async {
        var online = false;
        serve(
          () => online
              ? _config({'contact_phone': '+91 22 4601 8844'})
              : Exception('Failed host lookup'),
        );
        await SupportHandlers.launchCall();
        await SupportHandlers.launchWhatsApp();
        online = true;
        await SupportHandlers.launchCall();
        expect(launcher.launched, [
          'tel:+919930850993',
          'https://api.whatsapp.com/send?phone=919930850992',
          'tel:+912246018844',
        ]);
      },
    );

    test(
      'a number passed in (Contact Us, a property) is used as it is',
      () async {
        serve(() => _config({'contact_phone': '+91 22 4601 8844'}));
        await SupportHandlers.launchCall('+919000000001');
        await SupportHandlers.launchWhatsApp('919000000002');
        expect(launcher.launched, [
          'tel:+919000000001',
          'https://api.whatsapp.com/send?phone=919000000002',
        ]);
        expect(reads, 0);
      },
    );

    test('nothing set up (as in other tests): the built-in numbers', () async {
      await SupportHandlers.launchCall();
      await SupportHandlers.launchWhatsApp();
      expect(launcher.launched, [
        'tel:+919930850993',
        'https://api.whatsapp.com/send?phone=919930850992',
      ]);
    });
  });
}
