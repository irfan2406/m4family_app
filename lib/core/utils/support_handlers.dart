import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// The numbers the WhatsApp and Call buttons use when none is passed in.
class SupportContacts {
  const SupportContacts({required this.phone, required this.whatsapp});

  /// For `tel:`: digits and a leading +, e.g. `+919930850993`.
  final String phone;

  /// For WhatsApp: digits only, with the country code, e.g. `919930850992`.
  final String whatsapp;

  /// Before the admin's settings are known, or when the admin left one empty.
  static const builtIn = SupportContacts(
    phone: SupportHandlers.supportPhone,
    whatsapp: SupportHandlers.whatsappNumber,
  );

  /// From a `GET /api/config` answer: the Call number is the admin's
  /// `contact_phone` (the backend's rule: the same number as Contact Us),
  /// else the website's `SUPPORT_PHONE`; WhatsApp is the website's
  /// `SUPPORT_WHATSAPP`. The backend keeps WhatsApp on 919930850992 for now,
  /// so that stays the built-in number.
  static SupportContacts fromConfig(Object? payload) {
    final data = payload is Map ? payload['data'] : null;
    if (data is! Map) return builtIn;
    String? pick(List<String> keys) {
      for (final key in keys) {
        final value = (data[key] ?? '').toString().trim();
        if (value.isNotEmpty) return value;
      }
      return null;
    }

    final phone = _telNumber(pick(const ['contact_phone', 'SUPPORT_PHONE']));
    final whatsapp = _whatsAppNumber(pick(const ['SUPPORT_WHATSAPP']));
    return SupportContacts(
      phone: phone ?? builtIn.phone,
      whatsapp: whatsapp ?? builtIn.whatsapp,
    );
  }

  /// "+91 99308 50993" → "+919930850993"; null when it has too few digits.
  static String? _telNumber(String? raw) {
    if (raw == null) return null;
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 6) return null;
    return raw.trimLeft().startsWith('+') ? '+$digits' : digits;
  }

  /// "+91 99308 50992" → "919930850992"; a 10-digit Indian number gets 91.
  static String? _whatsAppNumber(String? raw) {
    if (raw == null) return null;
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 10) return '91$digits';
    return digits.length > 10 ? digits : null;
  }
}

class SupportHandlers {
  static const String whatsappNumber = '919930850992';
  static const String supportPhone = '+919930850993';
  static const String supportEmail = 'sales@m4group.in';

  /// Reads `GET /api/config`; set once by [LiveSyncScope] at the app root.
  /// Unset (as in tests), the built-in numbers are used.
  static Future<Object?> Function()? readAdminConfig;

  static SupportContacts? _adminContacts;

  /// Called when the admin saves the settings, so the next tap reads them
  /// again.
  static void forgetAdminContacts() => _adminContacts = null;

  /// The admin's numbers: read on the first tap, then kept until the admin
  /// changes the settings. If the server can't be reached the built-in
  /// numbers are used, and the next tap asks again.
  static Future<SupportContacts> adminContacts() async {
    final known = _adminContacts;
    if (known != null) return known;
    final read = readAdminConfig;
    if (read == null) return SupportContacts.builtIn;
    try {
      final payload = await read().timeout(const Duration(seconds: 4));
      if (payload is! Map || payload['data'] is! Map) {
        return SupportContacts.builtIn;
      }
      return _adminContacts = SupportContacts.fromConfig(payload);
    } catch (_) {
      return SupportContacts.builtIn;
    }
  }

  static const String helpCenterUrl =
      'http://localhost:5008/support/help-center';

  static const String scheduleVisitUrl =
      'http://localhost:5008/booking/schedule-visit';
  static const String corporateAddress =
      '604, 6th Floor, M4 Aura Heights, Maulana Shaukat Ali Road, Grant Road, Mumbai - 400007';

  static Future<void> launchWhatsApp([String? phone]) async {
    // Using the full api.whatsapp.com link for better reliability
    final Uri url = Uri.parse(
      'https://api.whatsapp.com/send?phone=${phone ?? (await adminContacts()).whatsapp}',
    );
    if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
      debugPrint('Could not launch $url');
    }
  }

  static Future<void> launchCall([String? phone]) async {
    final Uri url = Uri.parse('tel:${phone ?? (await adminContacts()).phone}');
    try {
      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
        throw 'Could not launch $url';
      }
    } catch (e) {
      debugPrint('Error launching call: $e');
    }
  }

  static Future<void> launchEmail([String? email]) async {
    final Uri url = Uri.parse('mailto:${email ?? supportEmail}');
    try {
      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
        throw 'Could not launch $url';
      }
    } catch (e) {
      debugPrint('Error launching email: $e');
    }
  }

  static Future<void> launchMap() async {
    // Using a more universal Google Maps URL that works better for redirection
    final String query = Uri.encodeComponent(corporateAddress);
    final Uri url = Uri.parse(
      "https://www.google.com/maps/dir/?api=1&destination=$query",
    );

    try {
      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
        throw 'Could not launch $url';
      }
    } catch (e) {
      debugPrint('Error launching maps: $e');
    }
  }

  static Future<void> openMap(String address) async {
    final String query = Uri.encodeComponent(address);
    final Uri url = Uri.parse(
      "https://www.google.com/maps/dir/?api=1&destination=$query",
    );

    try {
      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
        throw 'Could not launch $url';
      }
    } catch (e) {
      debugPrint('Error launching maps: $e');
    }
  }

  static Future<void> launchHelpCenter() async {
    final Uri url = Uri.parse(helpCenterUrl);
    if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
      debugPrint('Could not launch $url');
    }
  }
}
