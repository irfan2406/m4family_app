import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/live_sync_provider.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_relations_screen.dart';

/// Investor portal > Investor Relations.
///
/// The picture was a fixed stock photo, so the picture the admin set
/// (`investor_relations_hero_image`, which the website shows) never
/// appeared; and the page read the server once, so admin edits showed only
/// after reopening it. Now it follows the website and the admin, live.

/// A pretend server: the CMS page answers with an ETag (304 when unchanged),
/// the config as the live one does.
class _Server extends ApiClient {
  _Server() : super(baseUrl: 'http://api.example.com');

  Map<String, dynamic> page = {
    'title': 'Investor Relations',
    'content': 'First paragraph.\n\nSecond paragraph.',
  };
  int pageVersion = 1;
  Map<String, dynamic> config = {
    'investor_relations_hero_image': '/uploads/media/ir-hero.png',
    'contact_email': 'ir@example.com',
    'contact_phone': '9000000001',
  };
  final List<String?> cmsEtagsSent = [];

  Response _json(String path, Object body, {int code = 200, String? etag}) =>
      Response(
        requestOptions: RequestOptions(path: path),
        statusCode: code,
        data: body,
        headers: Headers.fromMap({
          if (etag != null) 'etag': [etag],
        }),
      );

  @override
  Future<Response> getCmsPage(
    String slug, {
    String portal = 'guest',
    String? ifNoneMatch,
  }) async {
    cmsEtagsSent.add(ifNoneMatch);
    final etag = 'W/"page-$pageVersion"';
    if (ifNoneMatch == etag) return _json('/api/cms/$slug', '', code: 304);
    return _json('/api/cms/$slug', {'status': true, 'data': page}, etag: etag);
  }

  @override
  Future<Response> getSystemConfig() async =>
      _json('/api/config', {'status': true, 'data': config});
}

class _FixedAuth extends AuthNotifier {
  _FixedAuth(super.api) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: const {'_id': 'i1', 'role': 'investor', 'fullName': 'Test'},
      bootstrapped: true,
    );
  }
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

  late ProviderContainer container;

  Future<_Server> pump(WidgetTester tester, {_Server? server}) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 3000);
    addTearDown(tester.view.reset);
    final s = server ?? _Server();
    final api = s;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => _FixedAuth(api)),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return const MaterialApp(home: InvestorRelationsScreen());
          },
        ),
      ),
    );
    await settle(tester);
    return s;
  }

  String imageUrl(WidgetTester tester) => tester
      .widget<CachedNetworkImage>(find.byType(CachedNetworkImage))
      .imageUrl;

  testWidgets("shows the admin's picture, 16:9, like the website", (
    tester,
  ) async {
    await pump(tester);
    expect(imageUrl(tester), 'http://api.example.com/uploads/media/ir-hero.png');
    final box = tester.getSize(
      find.ancestor(
        of: find.byType(CachedNetworkImage),
        matching: find.byType(AspectRatio),
      ),
    );
    expect(box.width / box.height, closeTo(16 / 9, 0.01));
    // The page text and contact details from the server.
    expect(find.text('INVESTOR RELATIONS'), findsWidgets);
    expect(find.text('First paragraph.'), findsOneWidget);
    expect(find.text('Second paragraph.'), findsOneWidget);
    expect(find.text('IR@EXAMPLE.COM'), findsOneWidget);
    expect(find.text('9000000001'), findsOneWidget);
    tester.takeException();
  });

  testWidgets('no admin picture: the stock photo, as on the website', (
    tester,
  ) async {
    final s = _Server()..config.remove('investor_relations_hero_image');
    await pump(tester, server: s);
    expect(imageUrl(tester), kInvestorRelationsFallbackImage);
    tester.takeException();
  });

  testWidgets('an admin edit to the page text shows without reopening', (
    tester,
  ) async {
    final s = await pump(tester);
    // Unchanged: a cheap check that sends the ETag back and changes nothing.
    await tester.pump(const Duration(seconds: 10));
    await settle(tester);
    expect(s.cmsEtagsSent.last, 'W/"page-1"');
    expect(find.text('First paragraph.'), findsOneWidget);

    // The admin edits the page.
    s.page = {
      'title': 'Investor<br />Relations',
      'content': 'Updated by the admin.',
    };
    s.pageVersion = 2;
    await tester.pump(const Duration(seconds: 10));
    await settle(tester);
    expect(find.text('Updated by the admin.'), findsOneWidget);
    expect(find.text('First paragraph.'), findsNothing);
    // <br /> breaks the title, as on the website.
    expect(find.text('INVESTOR\nRELATIONS'), findsOneWidget);
    tester.takeException();
  });

  testWidgets('an admin edit to the picture or contact shows live', (
    tester,
  ) async {
    final s = await pump(tester);
    s.config = {
      'investor_relations_hero_image': '/uploads/media/new-hero.png',
      'contact_email': 'new@example.com',
      'contact_phone': '9000000002',
    };
    // The app's 10s config check reports the change.
    container.read(liveSyncProvider.notifier).state = const LiveSyncEvent(
      1,
      {SyncTopic.config},
    );
    await settle(tester);
    expect(imageUrl(tester), 'http://api.example.com/uploads/media/new-hero.png');
    expect(find.text('NEW@EXAMPLE.COM'), findsOneWidget);
    expect(find.text('9000000002'), findsOneWidget);
    tester.takeException();
  });

  testWidgets("empty admin text and contact: the website's fallbacks", (
    tester,
  ) async {
    final s = _Server()
      ..page = {'title': '', 'content': ''}
      ..config = {'contact_email': '', 'contact_phone': ''};
    await pump(tester, server: s);
    expect(find.text('INVESTOR\nRELATIONS'), findsOneWidget);
    expect(
      find.textContaining('At M4 Family Developments, we pride ourselves'),
      findsOneWidget,
    );
    expect(find.text('SALES@M4GROUP.IN'), findsOneWidget);
    expect(find.text('+91 22 4601 8844'), findsOneWidget);
    tester.takeException();
  });
}

Future<void> settle(WidgetTester tester) async {
  // The pretend server answers in microtasks: plain frames are enough (no
  // real-time waits, which make the test fonts fail to load).
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}
