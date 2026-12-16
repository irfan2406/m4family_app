import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_home_screen.dart';
import 'package:m4_mobile/presentation/screens/home/dashboard_screen.dart';
import 'package:m4_mobile/presentation/screens/home/guest_dashboard_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_home_screen.dart';
import 'package:m4_mobile/presentation/screens/projects/project_list_screen.dart';
import 'package:m4_mobile/presentation/widgets/home_image_card.dart';
import 'package:m4_mobile/presentation/widgets/live_sync_scope.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Opening the app without internet left every property list empty ("NO
/// PROPERTIES YET") for the whole session: the load failed, and once the
/// server answered again its unchanged ETag said there was nothing to reload.
class _Server implements HttpClientAdapter {
  bool online = false;

  /// Only the screens' own downloads fail; the small checks still answer.
  bool downloadsFail = false;
  final downloads = <String, int>{};

  static const _data = <String, Object>{
    '/api/catalog/projects': [
      {
        '_id': 'p1',
        'title': 'Skai',
        'status': 'Ongoing',
        'location': {'name': 'Mazgaon'},
        'heroImage': '/u/p.jpg',
      },
    ],
    '/api/catalog/communities': [
      {'_id': 'c1', 'title': 'Mazgaon', 'image': '/u/m.jpg', 'updatedAt': '1'},
    ],
    '/api/config': <String, Object>{},
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    // Live sync sets its own receive timeout; the app's downloads do not.
    final check = options.receiveTimeout == const Duration(seconds: 20);
    final path = options.path;
    if (!online || (downloadsFail && !check)) {
      // What the phone reports without internet.
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'Failed host lookup',
      );
    }
    if (!check) downloads[path] = (downloads[path] ?? 0) + 1;
    final etag = '"$path"';
    if (options.headers['If-None-Match'] == etag) {
      return ResponseBody.fromString('', 304);
    }
    return ResponseBody.fromString(
      jsonEncode({'status': true, 'data': _data[path] ?? const []}),
      200,
      headers: {
        'content-type': ['application/json'],
        'etag': [etag],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// An empty temp folder, so no saved copy of the catalog hides the problem.
final class _EmptyTemp extends IOOverrides {
  _EmptyTemp(this.dir);
  final Directory dir;

  @override
  Directory getSystemTempDirectory() => dir;
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
    // Every request waits for the app's name and version, looked up once.
    PackageInfo.setMockInitialValues(
      appName: 'M4',
      packageName: 'm4',
      version: '1',
      buildNumber: '1',
      buildSignature: '',
    );
    // Fonts are not bundled with the tests and there is no picture cache
    // folder. Neither may finish loading during the real-time waits below, or
    // the missing files fail the tests.
    for (final channel in [
      'flutter/assets',
      'plugins.flutter.io/path_provider',
    ]) {
      binding.defaultBinaryMessenger.setMockMessageHandler(
        channel,
        (_) => Completer<ByteData?>().future,
      );
    }
  });
  setUp(() {
    temp = Directory.systemTemp.createTempSync('m4_offline_');
    IOOverrides.global = _EmptyTemp(temp);
    forgetCatalogMemo();
  });
  tearDown(() {
    IOOverrides.global = null;
    try {
      temp.deleteSync(recursive: true);
    } catch (_) {}
  });

  /// [seconds] of app time, letting real file reads finish in between.
  Future<void> wait(WidgetTester tester, int seconds) async {
    for (var i = 0; i < seconds * 2; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 500));
      // The wide test font overflows parts of these pages.
      tester.takeException();
    }
  }

  Future<_Server> open(
    WidgetTester tester,
    Widget page, {
    bool online = false,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 2400);
    addTearDown(tester.view.reset);
    final server = _Server()..online = online;
    final api = ApiClient(baseUrl: 'http://api.example.com');
    api.dio.httpClientAdapter = server;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: LiveSyncScope(
          child: MaterialApp(home: Scaffold(body: page)),
        ),
      ),
    );
    return server;
  }

  /// The first card's name in the open tab, or null when it has none.
  bool card(String title) => find
      .descendant(of: find.byType(HomeImageCard), matching: find.text(title))
      .evaluate()
      .isNotEmpty;

  final homes = <String, Widget Function()>{
    'guest': () => const GuestDashboardScreen(),
    'customer': () => const DashboardScreen(),
    'cp': () => const CpHomeScreen(),
    'investor': () => const InvestorHomeScreen(),
  };

  for (final MapEntry(key: portal, value: home) in homes.entries) {
    testWidgets('$portal home fills in when the internet returns', (
      tester,
    ) async {
      final server = await open(tester, home());
      await wait(tester, 15);
      final offline = card('Mazgaon');

      server.online = true;
      await wait(tester, 14);
      final community = card('Mazgaon');
      await tester.ensureVisible(find.text('PROPERTIES').first);
      await tester.tap(find.text('PROPERTIES').first);
      await wait(tester, 2);
      final property = card('Skai');
      await tester.pumpWidget(const SizedBox());

      expect(offline, isFalse);
      expect(community, isTrue, reason: 'community');
      expect(property, isTrue, reason: 'property');
    });
  }

  for (final MapEntry(key: portal, value: home) in homes.entries) {
    testWidgets('$portal home keeps its cards when a reload fails', (
      tester,
    ) async {
      final server = await open(tester, home(), online: true);
      await wait(tester, 8);
      final before = card('Mazgaon');
      server.online = false;
      await wait(tester, 12);
      // The checks answer again, so the page reloads; the reload fails.
      server
        ..online = true
        ..downloadsFail = true;
      await wait(tester, 24);
      final community = card('Mazgaon');
      await tester.ensureVisible(find.text('PROPERTIES').first);
      await tester.tap(find.text('PROPERTIES').first);
      await wait(tester, 2);
      final property = card('Skai');
      await tester.pumpWidget(const SizedBox());
      // Let the last retries end.
      await wait(tester, 10);

      expect(before, isTrue);
      expect(community, isTrue, reason: 'community');
      expect(property, isTrue, reason: 'property');
    });
  }

  final lists = <String, Widget>{
    'guest': const ProjectListScreen(guestMode: true),
    'customer and investor': const ProjectListScreen(),
    'cp': const ProjectListScreen(cpCatalogMode: true),
  };
  for (final MapEntry(key: portal, value: list) in lists.entries) {
    testWidgets('$portal Properties page fills in when the internet returns', (
      tester,
    ) async {
      final server = await open(tester, list);
      await wait(tester, 15);
      final offline = card('Skai');
      server.online = true;
      await wait(tester, 14);
      final shown = card('Skai');
      await tester.pumpWidget(const SizedBox());

      expect(offline, isFalse);
      expect(shown, isTrue);
    });
  }

  testWidgets('a failed property download is tried again even though the '
      'checks kept answering', (tester) async {
    final server = await open(
      tester,
      const ProjectListScreen(guestMode: true),
      online: true,
    );
    server.downloadsFail = true;
    await wait(tester, 15);
    final before = card('Skai');
    server.downloadsFail = false;
    await wait(tester, 24);
    final after = card('Skai');
    await tester.pumpWidget(const SizedBox());

    expect(before, isFalse);
    expect(after, isTrue);
  });

  testWidgets('with the internet on, nothing is downloaded twice', (
    tester,
  ) async {
    final server = await open(tester, const CpHomeScreen(), online: true);
    await wait(tester, 8);
    final first = Map.of(server.downloads);
    await wait(tester, 60);
    final later = Map.of(server.downloads);
    await tester.pumpWidget(const SizedBox());

    expect(first['/api/catalog/projects'], 1);
    expect(later, first);
  });
}
