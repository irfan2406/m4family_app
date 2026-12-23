import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:m4_mobile/core/network/trusted_roots.dart';
import 'package:m4_mobile/core/utils/app_toast.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

/// Keeps links to our own servers inside the app on Android older than 7.1.1.
///
/// Those phones do not trust Let's Encrypt, so their browser — and every
/// other app — refuses api.mym4family.com, the R2 file host and m4group.in
/// ("Your connection is not private"). The app itself trusts them
/// ([TrustedRoots]), so there:
/// * documents (PDF, Word, Excel…) are downloaded by the app and handed to the
///   phone's document viewer (or the share sheet when it has none);
/// * pages, pictures and videos open in the app's own web view, which uses the
///   same roots (network_security_config.xml).
///
/// Every other link (calls, WhatsApp, e-mail, maps, YouTube…) and every newer
/// phone goes through the normal url_launcher, untouched.
class OldAndroidLinks extends UrlLauncherPlatform {
  OldAndroidLinks._(this._inner);

  /// Wraps [inner] directly, for tests ([install] only wraps on old Android).
  @visibleForTesting
  OldAndroidLinks.wrap(UrlLauncherPlatform inner) : this._(inner);

  final UrlLauncherPlatform _inner;

  /// Puts the wrapper in front of url_launcher on old Android only.
  static Future<void> install() async {
    if (!Platform.isAndroid) return;
    if (await TrustedRoots.systemTrustsOurServers()) return;
    final current = UrlLauncherPlatform.instance;
    if (current is OldAndroidLinks) return;
    UrlLauncherPlatform.instance = OldAndroidLinks._(current);
  }

  /// Our servers, matched with their subdomains (api., www., pub-….r2.dev).
  static const _ourDomains = {'mym4family.com', 'm4group.in', 'r2.dev'};

  static const _documentTypes = {
    'pdf': 'application/pdf',
    'doc': 'application/msword',
    'docx':
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls': 'application/vnd.ms-excel',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'ppt': 'application/vnd.ms-powerpoint',
    'pptx':
        'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'csv': 'text/csv',
    'txt': 'text/plain',
    'rtf': 'application/rtf',
    'zip': 'application/zip',
  };

  static const _channel = MethodChannel('m4/download');

  /// Whether [uri] is a web address on one of our servers.
  @visibleForTesting
  static bool isOurs(Uri uri) {
    if (uri.scheme != 'https' && uri.scheme != 'http') return false;
    final host = uri.host.toLowerCase();
    return _ourDomains.any((d) => host == d || host.endsWith('.$d'));
  }

  /// The document type of [uri] (its MIME type), or null for anything else.
  @visibleForTesting
  static String? documentType(Uri uri) {
    final path = uri.path.toLowerCase();
    final dot = path.lastIndexOf('.');
    if (dot < 0 || dot < path.lastIndexOf('/')) return null;
    return _documentTypes[path.substring(dot + 1)];
  }

  @override
  LinkDelegate? get linkDelegate => _inner.linkDelegate;

  @override
  Future<bool> canLaunch(String url) => _inner.canLaunch(url);

  @override
  Future<bool> launch(
    String url, {
    required bool useSafariVC,
    required bool useWebView,
    required bool enableJavaScript,
    required bool enableDomStorage,
    required bool universalLinksOnly,
    required Map<String, String> headers,
    String? webOnlyWindowName,
  }) => _inner.launch(
    url,
    useSafariVC: useSafariVC,
    useWebView: useWebView,
    enableJavaScript: enableJavaScript,
    enableDomStorage: enableDomStorage,
    universalLinksOnly: universalLinksOnly,
    headers: headers,
    webOnlyWindowName: webOnlyWindowName,
  );

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) {
    final uri = Uri.tryParse(url);
    if (uri == null || !isOurs(uri)) return _inner.launchUrl(url, options);
    final type = documentType(uri);
    if (type != null) return _openDocument(uri, type);
    // The browser and Custom Tabs would refuse the certificate; the app's own
    // web view accepts it.
    return _inner.launchUrl(
      url,
      LaunchOptions(
        mode: PreferredLaunchMode.inAppWebView,
        webViewConfiguration: options.webViewConfiguration,
      ),
    );
  }

  @override
  Future<void> closeWebView() => _inner.closeWebView();

  @override
  Future<bool> supportsMode(PreferredLaunchMode mode) =>
      _inner.supportsMode(mode);

  @override
  Future<bool> supportsCloseForMode(PreferredLaunchMode mode) =>
      _inner.supportsCloseForMode(mode);

  Future<bool> _openDocument(Uri uri, String type) async {
    AppToast.info('Opening document…');
    try {
      final dir = Directory('${(await getTemporaryDirectory()).path}/m4_open');
      await dir.create(recursive: true);
      final segments = uri.pathSegments.where((s) => s.isNotEmpty);
      final name = segments.isEmpty
          ? 'M4-Document'
          : segments.last.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      final file = File('${dir.path}/$name');
      // Downloaded every time, so an edited file is never shown stale.
      await Dio().download(uri.toString(), file.path);
      final opened =
          await _channel.invokeMethod<bool>('open', {
            'path': file.path,
            'mime': type,
          }) ??
          false;
      if (!opened) {
        // No viewer for this type on the phone: offer it to other apps.
        await Share.shareXFiles([XFile(file.path, mimeType: type)]);
      }
      return true;
    } catch (e) {
      debugPrint('OldAndroidLinks: $e');
      AppToast.error('Could not open this document. Please try again.');
      // True: the error is already shown, so callers add no second message.
      return true;
    }
  }
}
