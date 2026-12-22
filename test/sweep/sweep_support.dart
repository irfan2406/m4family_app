import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/main.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';

import '../support/fake_webview_platform.dart';

/// Phone sizes (dp) checked on every page: smallest Android, small, common,
/// Pixel-class, large (S Ultra), largest iPhone-class.
const sweepSizes = <Size>[
  Size(320, 640),
  Size(360, 640),
  Size(360, 800),
  Size(393, 852),
  Size(412, 915),
  Size(430, 932),
];

/// Phone text sizes: normal and the largest the app allows (main.dart caps 1.5).
const sweepTextScales = <double>[1.0, 1.5];

const _user = {
  '_id': 'u1',
  'fullName': 'Aarav Venkataraman Iyer',
  'name': 'Aarav Venkataraman Iyer',
  'email': 'aarav.venkataraman.iyer@example.com',
  'phone': '+91 98765 43210',
  'mobile': '+91 98765 43210',
  'companyName': 'Venkataraman Realty Partners',
  'role': 'customer',
};

final _project = {
  '_id': 'p1',
  'title': 'Skai Residences Mazgaon Tower',
  'slug': 'skai',
  'status': 'Ongoing',
  'location': {'name': 'Mazgaon, Mumbai'},
  'heroImage': '/uploads/p1.jpg',
  'images': ['/uploads/p1.jpg'],
  'description': 'Sea-facing homes above the harbour with long views.',
  'configurations': ['1 BHK', '2 BHK', '3 BHK'],
  'amenities': [],
  'construction': {'overallProgress': 40, 'phases': []},
};

final _community = {
  '_id': 'c1',
  'slug': 'mazgaon',
  'title': 'Mazgaon',
  'overview': 'A community in the making, rising above the harbour',
  'image': '/uploads/c1.jpg',
};

/// One canned answer for any request: lists for list endpoints, objects for
/// single items and dashboards. Shapes only need to be close enough for each
/// page to lay out.
Object? sweepData(String path) {
  final p = path.split('?').first;
  bool has(String s) => p.contains(s);
  if (has('/auth/me') || p.endsWith('/profile') || has('/user/me')) {
    return _user;
  }
  if (RegExp(r'/projects/[^/]+$').hasMatch(p) && !has('community')) {
    return _project;
  }
  if (has('/projects'))
    return [
      _project,
      {..._project, '_id': 'p2'},
    ];
  if (RegExp(r'/communities/[^/]+$').hasMatch(p)) return _community;
  if (has('/communities')) return [_community];
  if (has('config') ||
      has('dashboard') ||
      has('summary') ||
      has('wallet') ||
      has('stats') ||
      has('cms') ||
      has('analytics')) {
    return <String, dynamic>{};
  }
  return <dynamic>[];
}

class _SweepAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = jsonEncode({'status': true, 'data': sweepData(options.path)});
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

ApiClient sweepApi() {
  final api = ApiClient(baseUrl: 'http://localhost');
  api.dio.httpClientAdapter = _SweepAdapter();
  return api;
}

/// Overrides that open the real app signed in as [role] (null = guest), on
/// the canned data above.
List<Override> sweepOverrides(String? role) {
  final api = sweepApi();
  return [
    apiClientProvider.overrideWithValue(api),
    authProvider.overrideWith((ref) => _SweepAuth(api, role)),
  ];
}

/// Plugin channels the app touches on start; answered with nothing.
void mockSweepPlugins() {
  final binding = TestWidgetsFlutterBinding.instance;
  for (final ch in [
    'plugins.it_nomads.com/flutter_secure_storage',
    'plugins.flutter.io/shared_preferences',
    'plugins.flutter.io/path_provider',
  ]) {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      MethodChannel(ch),
      (call) async => null,
    );
  }
}

class _SweepAuth extends AuthNotifier {
  _SweepAuth(super.api, String? role) {
    state = role == null
        ? AuthState(bootstrapped: true)
        : AuthState(
            status: AuthStatus.authenticated,
            role: role,
            user: {..._user, 'role': role},
            bootstrapped: true,
          );
  }
}

bool _fontsLoaded = false;

/// The app's real Google fonts (copied from the phone's font cache into
/// test/sweep/fonts), registered under the family names google_fonts gives
/// its TextStyles ("Inter_600", "Gelasio_700italic"…). A weight the phone
/// had not downloaded uses the nearest one there is. Without this every
/// page would lay out in the wide square test font and report false faults.
Future<void> loadSweepFonts() async {
  if (_fontsLoaded) return;
  _fontsLoaded = true;
  final dir = Directory('test/sweep/fonts');
  final files = <String, Map<int, File>>{};
  for (final e in dir.listSync().whereType<File>()) {
    final name = e.uri.pathSegments.last.replaceAll('.ttf', '');
    final i = name.lastIndexOf('_');
    final family = name.substring(0, i);
    final variant = name.substring(i + 1);
    if (variant.contains('italic')) continue;
    final weight = variant == 'regular' ? 400 : int.parse(variant);
    (files[family] ??= {})[weight] = e;
  }
  for (final entry in files.entries) {
    final weights = entry.value.keys.toList();
    for (var w = 100; w <= 900; w += 100) {
      weights.sort((a, b) => (a - w).abs().compareTo((b - w).abs()));
      final bytes = entry.value[weights.first]!.readAsBytesSync();
      final v = w == 400 ? 'regular' : '$w';
      for (final name in [
        '${entry.key}_$v',
        '${entry.key}_${w == 400 ? '' : w}italic',
      ]) {
        final loader = FontLoader(name)
          ..addFont(Future.value(ByteData.sublistView(bytes)));
        await loader.load();
      }
    }
  }
}

/// Runs [body] ignoring only google_fonts' "not in the assets" notices: the
/// fonts are registered by [loadSweepFonts], but google_fonts still tries
/// its own loading and reports into the zone.
Future<void> runIgnoringFontFetch(Future<void> Function() body) async {
  Object? failure;
  StackTrace? stack;
  final unexpected = <Object>[];
  await runZonedGuarded(
    () async {
      try {
        await body();
      } catch (e, s) {
        failure = e;
        stack = s;
      }
    },
    (e, s) {
      final s = e.toString();
      if (s.contains('allowRuntimeFetching') ||
          s.contains('MissingPlatformDirectoryException') ||
          s.contains('MissingPluginException')) {
        return;
      }
      unexpected.add(e);
    },
  );
  if (failure != null) Error.throwWithStackTrace(failure!, stack!);
  expect(unexpected, isEmpty);
}

/// A layout fault seen on one page at one size.
class SweepFault {
  SweepFault(this.route, this.size, this.scale, this.message, this.where);
  final String route;
  final Size size;
  final double scale;
  final String message;
  final String where;
  @override
  String toString() =>
      '$route @ ${size.width.toInt()}x${size.height.toInt()} '
      'x$scale: $message  [$where]';
}

String _where(String text) {
  final m = RegExp(
    r'(lib/presentation/[^\s:]+\.dart):(\d+)',
  ).firstMatch(text.replaceAll('\\', '/'));
  return m == null ? '?' : '${m.group(1)}:${m.group(2)}';
}

bool _ignored(String text) =>
    text.contains('allowRuntimeFetching') ||
    text.contains('NetworkImageLoadException') ||
    text.contains('HTTP request failed') ||
    text.contains('image resource service') ||
    text.contains('Invalid image data') ||
    text.contains('MissingPluginException');

/// Visits [routes] as [role] (null = guest) at every sweep size and text
/// scale and returns the layout faults found.
Future<List<SweepFault>> sweepRoutes(
  WidgetTester tester, {
  required String? role,
  required List<String> routes,
  StateProvider<int>? tabs,
  int tabCount = 0,
  void Function(String route)? onRoute,
}) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  await tester.runAsync(loadSweepFonts);
  installFakeWebViewPlatform();
  mockSweepPlugins();
  final faults = <SweepFault>[];
  final seen = <String>{};
  var route = '';
  var size = sweepSizes.first;
  var scale = 1.0;
  final oldOnError = FlutterError.onError;
  FlutterError.onError = (d) {
    final text = d.toString();
    if (_ignored(text)) return;
    final first = d.exceptionAsString().split('\n').first;
    final key = '$route|${size.width}|${size.height}|$scale|$first';
    if (seen.add(key)) {
      faults.add(SweepFault(route, size, scale, first, _where(text)));
    }
  };

  tester.view.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(top: 24, bottom: 48);
  tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 48);
  tester.view.physicalSize = sweepSizes.first;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  await tester.pumpWidget(
    ProviderScope(overrides: sweepOverrides(role), child: const M4FamilyApp()),
  );
  await sweepFrames(tester, 6);
  final router = GoRouter.of(tester.element(find.byType(Navigator).first));
  final container = ProviderScope.containerOf(
    tester.element(find.byType(MaterialApp)),
  );

  Future<void> checkAllSizes() async {
    for (final s in sweepTextScales) {
      for (final z in sweepSizes) {
        size = z;
        scale = s;
        tester.view.physicalSize = z;
        tester.platformDispatcher.textScaleFactorTestValue = s;
        await sweepFrames(tester, 2);
      }
    }
  }

  if (tabs != null) {
    router.go('/');
    await sweepFrames(tester, 6);
    for (var i = 0; i < tabCount; i++) {
      route = 'tab $i';
      onRoute?.call(route);
      size = sweepSizes.first;
      scale = 1.0;
      tester.view.physicalSize = size;
      tester.platformDispatcher.textScaleFactorTestValue = 1.0;
      container.read(tabs.notifier).state = i;
      await sweepFrames(tester, 8);
      await checkAllSizes();
    }
  }

  for (final r in routes) {
    route = r;
    onRoute?.call(r);
    size = sweepSizes.first;
    scale = 1.0;
    tester.view.physicalSize = size;
    tester.platformDispatcher.textScaleFactorTestValue = 1.0;
    router.go(r);
    await sweepFrames(tester, 8);
    await checkAllSizes();
  }
  // Let every page's timers run out before the test ends.
  await tester.pumpWidget(const SizedBox());
  await sweepFrames(tester, 30);
  FlutterError.onError = oldOnError;
  return faults;
}

/// Lets [n] quarter-second frames pass (and pending async work run).
Future<void> sweepFrames(WidgetTester tester, int n) async {
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}
