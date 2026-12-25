import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/custom_views/guest_custom_views_screen.dart';

/// Custom Views page: the admin's Showcase pictures (Content Hub › Showcase)
/// are shown one per row, full width, in the 16:9 shape of a video, as the
/// uploaded picture itself — filling the frame, with no dark shading and no
/// text over it (asked for on Dec 24, 2026; they were small two-up tiles with
/// a black fade and the title on top).
class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://api.example.com');

  List<dynamic> showcase = const [
    {'title': 'Test', 'thumbnail': '/uploads/media/living.jpg'},
    {'title': 'Logo board', 'image': '/uploads/media/board.png'},
    {'title': 'No picture yet'},
    // The title is optional in the admin now: the picture still shows.
    {'title': '', 'coverImage': '/uploads/media/untitled.webp'},
  ];

  Response _ok(String path, Object? data) => Response(
    requestOptions: RequestOptions(path: path),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getPublicConfig() async => _ok('/api/config', const {
    'customization_hero_title': 'Exquisite selection only for discerning few',
    'customization_description': 'Experience the pinnacle of luxury.',
  });

  @override
  Future<Response> getContent(
    String type, {
    String role = 'guest',
    String? projectId,
  }) async => _ok('/api/content', type == 'showcase' ? showcase : const []);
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

  Future<void> pump(WidgetTester tester, {double width = 411}) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = Size(width, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_FakeApi())],
        child: const MaterialApp(home: GuestCustomViewsScreen()),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  List<CachedNetworkImage> pictures(WidgetTester tester) => tester
      .widgetList<CachedNetworkImage>(find.byType(CachedNetworkImage))
      .toList();

  testWidgets('one full-width 16:9 picture per row, the uploaded file', (
    tester,
  ) async {
    await pump(tester);
    expect(tester.takeException(), isNull);

    final shown = pictures(tester);
    // The post without a picture has nothing to show.
    expect(shown.map((p) => p.imageUrl).toList(), [
      'http://api.example.com/uploads/media/living.jpg',
      'http://api.example.com/uploads/media/board.png',
      'http://api.example.com/uploads/media/untitled.webp',
    ]);
    for (final p in shown) {
      // The picture fills its frame (a PNG too), at full quality.
      expect(p.fit, BoxFit.cover);
      expect(p.memCacheWidth, 1080);
    }

    final frames = tester
        .widgetList<AspectRatio>(
          find.ancestor(
            of: find.byType(CachedNetworkImage),
            matching: find.byType(AspectRatio),
          ),
        )
        .toList();
    expect(frames, hasLength(3));
    for (final f in frames) {
      expect(f.aspectRatio, 16 / 9);
    }

    // Full width: the page's 25 side margins only, one under the other.
    final first = tester.getRect(find.byType(CachedNetworkImage).first);
    final second = tester.getRect(find.byType(CachedNetworkImage).last);
    expect(first.left, 25);
    expect(first.width, 411 - 50);
    expect(first.height, closeTo((411 - 50) * 9 / 16, 0.01));
    expect(second.left, 25);
    expect(second.top, greaterThan(first.bottom));
  });

  testWidgets('no text and no shading over the pictures', (tester) async {
    await pump(tester);

    // No title on or under the pictures.
    expect(find.text('TEST'), findsNothing);
    expect(find.text('Test'), findsNothing);
    expect(find.text('LOGO BOARD'), findsNothing);
    expect(find.text('NO PICTURE YET'), findsNothing);

    // Nothing is painted over a picture: no gradient fade, no tint layer.
    for (final element in find.byType(CachedNetworkImage).evaluate()) {
      final stacks = find.ancestor(
        of: find.byWidget(element.widget),
        matching: find.byType(Stack),
      );
      for (final s in tester.widgetList<Stack>(stacks)) {
        expect(
          s.children.whereType<Container>().where(
            (c) =>
                c.decoration is BoxDecoration &&
                (c.decoration! as BoxDecoration).gradient != null,
          ),
          isEmpty,
        );
      }
    }
    final gradients = tester
        .widgetList<Container>(find.byType(Container))
        .where(
          (c) =>
              c.decoration is BoxDecoration &&
              (c.decoration! as BoxDecoration).gradient != null,
        );
    expect(gradients, isEmpty);
  });

  testWidgets('the first picture sits 32 under the text (was 100)', (
    tester,
  ) async {
    await pump(tester);
    final text = tester.getRect(
      find.text('Experience the pinnacle of luxury.'),
    );
    final picture = tester.getRect(find.byType(CachedNetworkImage).first);
    expect(picture.top - text.bottom, closeTo(32, 0.5));
  });

  testWidgets('screen readers still hear each picture\'s title', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(tester);
    expect(find.bySemanticsLabel('Test'), findsOneWidget);
    expect(find.bySemanticsLabel('Logo board'), findsOneWidget);
    handle.dispose();
  });

  for (final width in <double>[320, 360, 411]) {
    testWidgets('${width.toInt()}dp: lays out without overflow', (
      tester,
    ) async {
      await pump(tester, width: width);
      expect(tester.takeException(), isNull);
      final rect = tester.getRect(find.byType(CachedNetworkImage).first);
      expect(rect.width, width - 50);
    });
  }
}
