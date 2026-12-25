import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/utils/image_variants.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/about/about_screen.dart';

/// Who We Are › About: the admin's main banner (CMS about-us `media[0]`, the
/// "M4 GROUP" picture) is shown as uploaded — whole, in its own shape, with
/// nothing painted over it. It used to sit in a fixed 200-tall box (edges cut
/// off) under a black fade that darkened its bottom (asked Dec 24, 2026).
const _bucket = 'https://pub-5a1384bd1cd04b29bc2523807d384a92.r2.dev/m4/';

class _FakeApi extends ApiClient {
  _FakeApi(this.page) : super(baseUrl: 'http://api.example.com');
  final Map<String, dynamic> page;

  @override
  Future<Response> getPublicConfig() async => Response(
    requestOptions: RequestOptions(path: '/api/config'),
    statusCode: 200,
    data: const {'status': true, 'data': <String, dynamic>{}},
  );

  @override
  Future<Response> getCmsPage(
    String slug, {
    String portal = 'guest',
    String? ifNoneMatch,
  }) async {
    return Response(
      requestOptions: RequestOptions(path: '/api/cms/$slug'),
      statusCode: 200,
      data: {'status': true, 'data': page},
    );
  }
}

/// The live page's shape: media + mediaVariants (with the size).
Map<String, dynamic> _page(String banner, {int? w, int? h}) => {
  'title': 'About M4',
  'media': [banner, 'removed', 'removed'],
  'mediaVariants': [
    if (w != null)
      {
        'card': '${_bucket}variants/banner.jpg.1000w.webp',
        'large': '${_bucket}variants/banner.jpg.1920w.webp',
        'width': w,
        'height': h,
      }
    else
      null,
    null,
    null,
  ],
  'pillars': const [],
  'milestones': const [],
};

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    final tmp = Directory.systemTemp.createTempSync('m4_variants');
    imageVariantsFile = () => File('${tmp.path}/variants.json');
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });
  tearDown(resetImageVariants);

  Future<void> pump(
    WidgetTester tester,
    _FakeApi api, {
    double width = 411,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = Size(width, 3000);
    addTearDown(tester.view.reset);
    // What the real ApiClient does with every reply: note the picture sizes
    // (outside the fake clock: it starts a real save timer).
    await tester.runAsync(() async => recordImageVariants(api.page));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: const MaterialApp(home: AboutScreen(embedded: true)),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Finder banner() => find.byWidgetPredicate(
    (w) => w is CachedNetworkImage && w.imageUrl.contains('banner.jpg'),
  );

  /// Any gradient painted between the banner picture and the card's edge.
  List<Gradient> gradientsOver(WidgetTester tester) {
    final stack = tester.widget<Stack>(
      find.ancestor(of: banner(), matching: find.byType(Stack)).first,
    );
    final found = <Gradient>[];
    for (final child in stack.children) {
      final inner = child is Positioned ? child.child : child;
      if (inner is DecoratedBox && inner.decoration is BoxDecoration) {
        final g = (inner.decoration as BoxDecoration).gradient;
        if (g != null) found.add(g);
      }
      if (inner is Container && inner.decoration is BoxDecoration) {
        final g = (inner.decoration! as BoxDecoration).gradient;
        if (g != null) found.add(g);
      }
    }
    return found;
  }

  testWidgets('no dark fade over the banner', (tester) async {
    await pump(
      tester,
      _FakeApi(_page('/uploads/media/banner.jpg', w: 1920, h: 1080)),
    );
    expect(tester.takeException(), isNull);
    expect(banner(), findsOneWidget);
    expect(gradientsOver(tester), isEmpty);
    // The picture is the topmost layer of its card.
    final stack = tester.widget<Stack>(
      find.ancestor(of: banner(), matching: find.byType(Stack)).first,
    );
    expect(stack.children.last, isA<CachedNetworkImage>());
  });

  testWidgets('shown whole, in the upload\'s own 16:9 shape', (tester) async {
    await pump(
      tester,
      _FakeApi(_page('/uploads/media/banner.jpg', w: 1920, h: 1080)),
    );
    final r = tester.getRect(banner());
    expect(r.width / r.height, closeTo(1920 / 1080, 0.01));
    final img = tester.widget<CachedNetworkImage>(banner());
    expect(img.fit, BoxFit.cover);
    // The backend's 1920 px copy.
    expect(img.imageUrl, '${_bucket}variants/banner.jpg.1920w.webp');
  });

  testWidgets('another shape the admin uploads is followed too', (
    tester,
  ) async {
    await pump(
      tester,
      _FakeApi(_page('/uploads/media/banner.jpg', w: 1200, h: 600)),
    );
    final r = tester.getRect(banner());
    expect(r.width / r.height, closeTo(2.0, 0.01));
  });

  testWidgets('size not known: 16:9', (tester) async {
    await pump(tester, _FakeApi(_page('/uploads/media/banner.jpg')));
    final r = tester.getRect(banner());
    expect(r.width / r.height, closeTo(16 / 9, 0.01));
  });

  testWidgets('no admin picture: the default panel stays as it was', (
    tester,
  ) async {
    await pump(tester, _FakeApi(_page('')));
    expect(banner(), findsNothing);
    expect(find.text('M4'), findsOneWidget);
    final panel = tester.getRect(
      find
          .ancestor(of: find.text('M4'), matching: find.byType(Container))
          .first,
    );
    expect(panel.height, 200);
  });

  for (final width in <double>[320, 360, 411]) {
    testWidgets('${width.toInt()}dp: no overflow', (tester) async {
      await pump(
        tester,
        _FakeApi(_page('/uploads/media/banner.jpg', w: 1920, h: 1080)),
        width: width,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
