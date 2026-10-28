import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_blurhash/flutter_blurhash.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m4_mobile/core/utils/image_variants.dart';
import 'package:m4_mobile/core/utils/media_url.dart';
import 'package:m4_mobile/presentation/widgets/blur_placeholder.dart';

/// The backend's small copies of uploaded pictures (`…Variants` fields): read
/// from any reply, looked up by the original URL in any of its three forms,
/// and the original kept whenever there is no copy.
void main() {
  const r2 = 'https://pub-5a1384bd1cd04b29bc2523807d384a92.r2.dev/m4/variants';
  const hash = 'LFI~_g%%BYmPBsaJDiR-yDsRRPOu';

  Map<String, dynamic> copies(String file, {String? blurhash = hash}) => {
    'thumb': '$r2/$file.400w.webp',
    'card': '$r2/$file.1000w.webp',
    'large': '$r2/$file.1920w.webp',
    'blurhash': ?blurhash,
    'width': 1920,
    'height': 1080,
  };

  late Directory tmp;

  setUp(() {
    resetImageVariants();
    tmp = Directory.systemTemp.createTempSync('m4_variants_test');
    imageVariantsFile = () => File('${tmp.path}/variants.json');
  });

  tearDown(() {
    resetImageVariants();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  test('a string field and its xVariants sibling (projects list)', () {
    recordImageVariants({
      'status': true,
      'data': [
        {
          'title': 'SKAI',
          'heroImage': '/uploads/media/med-1.jpg',
          'heroImageVariants': copies('med-1.jpg'),
        },
      ],
    });

    // Raw, resolved against the API host, and the bucket's direct URL.
    for (final original in [
      '/uploads/media/med-1.jpg',
      'https://api.mym4family.com/uploads/media/med-1.jpg',
      '${kMediaBucketBase}med-1.jpg',
    ]) {
      expect(sizedImageUrl(original, ImageSize.thumb), '$r2/med-1.jpg.400w.webp');
      expect(sizedImageUrl(original, ImageSize.card), '$r2/med-1.jpg.1000w.webp');
      expect(sizedImageUrl(original, ImageSize.large), '$r2/med-1.jpg.1920w.webp');
      expect(imageBlurhash(original), hash);
    }
  });

  test('a list and its xVariants list, in order, null = no copies', () {
    recordImageVariants({
      'exteriorImages': [
        '/uploads/media/a.jpg',
        'https://images.unsplash.com/photo-1',
        '/uploads/media/c.jpg',
      ],
      'exteriorImagesVariants': [copies('a.jpg'), null, copies('c.jpg')],
    });

    expect(sizedImageUrl('/uploads/media/a.jpg', ImageSize.card),
        '$r2/a.jpg.1000w.webp');
    expect(sizedImageUrl('/uploads/media/c.jpg', ImageSize.card),
        '$r2/c.jpg.1000w.webp');
    // The outside link keeps its own URL.
    expect(sizedImageUrl('https://images.unsplash.com/photo-1', ImageSize.card),
        'https://images.unsplash.com/photo-1');
  });

  test('a picture object carries variants inside (hero slider)', () {
    recordImageVariants({
      'data': {
        'heroSliderImages': [
          {
            'url': '/uploads/media/banner.jpg',
            'label': '',
            'variants': {
              'thumb': '$r2/banner.jpg.400w.webp',
              'card': '$r2/banner.jpg.1000w.webp',
              'large': '$r2/banner.jpg.1920w.webp',
            },
            'blurhash': hash,
            'width': 1920,
            'height': 1080,
          },
        ],
      },
    });

    expect(sizedImageUrl('/uploads/media/banner.jpg', ImageSize.large),
        '$r2/banner.jpg.1920w.webp');
    expect(imageBlurhash('/uploads/media/banner.jpg'), hash);
    expect(imageVariantsOf('/uploads/media/banner.jpg')!.width, 1920);
  });

  test('nested replies (project detail amenities, progress photos)', () {
    recordImageVariants({
      'data': {
        'amenities': [
          {
            'name': 'lobby',
            'icon': '/uploads/media/lobby.png',
            'iconVariants': copies('lobby.png', blurhash: null),
          },
        ],
        'progressPhases': [
          {
            'images': [
              {
                'url': '/uploads/media/site.png',
                'caption': '',
                'variants': copies('site.png', blurhash: null),
                'blurhash': hash,
              },
            ],
          },
        ],
      },
    });

    expect(sizedImageUrl('/uploads/media/lobby.png', ImageSize.thumb),
        '$r2/lobby.png.400w.webp');
    expect(sizedImageUrl('/uploads/media/site.png', ImageSize.card),
        '$r2/site.png.1000w.webp');
    expect(imageBlurhash('/uploads/media/site.png'), hash);
  });

  test('no copies: the URL comes back unchanged', () {
    expect(sizedImageUrl('/uploads/media/unknown.jpg', ImageSize.card),
        '/uploads/media/unknown.jpg');
    expect(sizedImageUrl('', ImageSize.card), '');
    expect(sizedImageUrl('assets/hero.jpg', ImageSize.large), 'assets/hero.jpg');
    expect(imageBlurhash('/uploads/media/unknown.jpg'), isNull);

    // Copies that are not web URLs are ignored, as are data: originals.
    recordImageVariants({
      'heroImage': '/uploads/media/x.jpg',
      'heroImageVariants': {'card': 'not-a-url'},
      'image': 'data:image/png;base64,AAAA',
      'imageVariants': copies('y.jpg'),
    });
    expect(sizedImageUrl('/uploads/media/x.jpg', ImageSize.card),
        '/uploads/media/x.jpg');
  });

  test('a missing size falls back to the next larger copy, then smaller', () {
    recordImageVariants({
      'image': '/uploads/media/p.jpg',
      'imageVariants': {'card': '$r2/p.jpg.1000w.webp'},
    });
    expect(sizedImageUrl('/uploads/media/p.jpg', ImageSize.thumb),
        '$r2/p.jpg.1000w.webp');
    expect(sizedImageUrl('/uploads/media/p.jpg', ImageSize.large),
        '$r2/p.jpg.1000w.webp');
  });

  test('a reply it cannot read never throws', () {
    expect(() => recordImageVariants(null), returnsNormally);
    expect(() => recordImageVariants('plain text'), returnsNormally);
    expect(() => recordImageVariants([1, 'a', null, {}]), returnsNormally);
    expect(
      () => recordImageVariants({'xVariants': 'oops', 'x': 3, 'variants': 7}),
      returnsNormally,
    );
  });

  test('saved on the phone and loaded on the next launch', () async {
    recordImageVariants({
      'heroImage': '/uploads/media/s.jpg',
      'heroImageVariants': copies('s.jpg'),
    });
    await flushImageVariants();

    resetImageVariants(); // a new launch
    expect(sizedImageUrl('/uploads/media/s.jpg', ImageSize.card),
        '/uploads/media/s.jpg');
    await loadSavedImageVariants();
    expect(sizedImageUrl('/uploads/media/s.jpg', ImageSize.card),
        '$r2/s.jpg.1000w.webp');
    expect(imageBlurhash('/uploads/media/s.jpg'), hash);
  });

  test('a live reply wins over the saved copy; a damaged file is ignored',
      () async {
    imageVariantsFile().writeAsStringSync(
      '{"media:s.jpg":{"c":"$r2/old.webp"}}',
    );
    recordImageVariants({
      'heroImage': '/uploads/media/s.jpg',
      'heroImageVariants': copies('s.jpg'),
    });
    await loadSavedImageVariants();
    expect(sizedImageUrl('/uploads/media/s.jpg', ImageSize.card),
        '$r2/s.jpg.1000w.webp');

    resetImageVariants();
    imageVariantsFile().writeAsStringSync('{not json');
    await expectLater(loadSavedImageVariants(), completes);
    expect(sizedImageUrl('/uploads/media/s.jpg', ImageSize.card),
        '/uploads/media/s.jpg');
  });

  group('blurPlaceholder', () {
    setUp(() {
      recordImageVariants({
        'heroImage': '/uploads/media/b.jpg',
        'heroImageVariants': copies('b.jpg'),
      });
    });

    test('the blurred preview for a photo drawn with cover', () {
      final w = blurPlaceholder('/uploads/media/b.jpg');
      expect(w, isA<Container>());
      final image = ((w as Container).decoration as BoxDecoration).image!;
      expect(image.image, const BlurHashImage(hash));
    });

    test('the caller\'s placeholder when there is no preview to show', () {
      const orElse = SizedBox(key: Key('else'));
      // No blurhash for this picture.
      expect(blurPlaceholder('/uploads/media/none.jpg', orElse: orElse),
          same(orElse));
      // A contained picture (a transparent logo) never gets a blurred box.
      expect(
        blurPlaceholder('/uploads/media/b.jpg',
            fit: BoxFit.contain, orElse: orElse),
        same(orElse),
      );
    });

    testWidgets('fills a sized frame without errors', (t) async {
      await t.pumpWidget(
        Center(
          child: SizedBox(
            width: 200,
            height: 100,
            child: blurPlaceholder('/uploads/media/b.jpg'),
          ),
        ),
      );
      await t.pump();
      expect(t.getSize(find.byType(Container)), const Size(200, 100));
      expect(t.takeException(), isNull);
    });
  });
}
