/// Small copies of the admin's uploaded pictures.
///
/// The backend keeps every upload as the admin sent it (often 2–20 MB) and
/// also makes three WebP copies of it, sent next to the original in the API:
///
/// * a string field `x` gets a sibling `xVariants`
///   (`"heroImage": "/uploads/…jpg", "heroImageVariants": {thumb, card, large,
///   blurhash, width, height}`);
/// * a list `x` gets a list `xVariants` in the same order, `null` where a
///   picture has no copies (outside links, SVG, missing files);
/// * a picture object `{url, …}` carries `variants` (and `blurhash`, `width`,
///   `height`) inside itself — the hero slider, construction photos.
///
/// Every API reply is read once by [recordImageVariants] (an interceptor in
/// `ApiClient`), so screens keep passing the original URL around exactly as
/// before and only ask for the copy at the point of drawing, with
/// [sizedImageUrl]. A picture without copies — or one the registry hasn't
/// heard of — simply keeps its original URL, so nothing breaks before, during
/// or after the backend change. Anything that looks at the URL itself (PNG vs
/// photo fit, video/PDF checks, stock-photo filtering) keeps using the
/// original.
///
/// The registry is saved on the phone ([loadSavedImageVariants]) because the
/// home screens draw from their own saved copy of the catalog before the first
/// reply arrives; without it a cold start would begin downloading originals.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:m4_mobile/core/utils/media_url.dart';

/// Which copy to draw. The backend's widths: thumb 400 px, card 1000 px,
/// large 1920 px (never upscaled: a small picture's copies may share a URL).
enum ImageSize {
  /// Small tiles and avatars.
  thumb,

  /// Cards in lists and rows.
  card,

  /// Full-width banners, hero pictures and full-screen galleries.
  large,
}

/// The copies of one uploaded picture.
class ImageVariantSet {
  const ImageVariantSet({
    this.thumb,
    this.card,
    this.large,
    this.blurhash,
    this.width,
    this.height,
  });

  final String? thumb;
  final String? card;
  final String? large;

  /// A short code for an instant blurred preview of the picture.
  final String? blurhash;

  /// The original's size (after rotation), for its aspect ratio.
  final int? width;
  final int? height;

  /// The URL for [size]; a missing size falls back to the next larger copy,
  /// then the next smaller one.
  String? urlFor(ImageSize size) {
    final order = switch (size) {
      ImageSize.thumb => [thumb, card, large],
      ImageSize.card => [card, large, thumb],
      ImageSize.large => [large, card, thumb],
    };
    for (final u in order) {
      if (u != null) return u;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    if (thumb != null) 't': thumb,
    if (card != null) 'c': card,
    if (large != null) 'l': large,
    if (blurhash != null) 'b': blurhash,
    if (width != null) 'w': width,
    if (height != null) 'h': height,
  };

  static ImageVariantSet? fromJson(dynamic j) {
    if (j is! Map) return null;
    final set = ImageVariantSet(
      thumb: _httpOrNull(j['t']),
      card: _httpOrNull(j['c']),
      large: _httpOrNull(j['l']),
      blurhash: _textOrNull(j['b']),
      width: _intOrNull(j['w']),
      height: _intOrNull(j['h']),
    );
    return set._isEmpty ? null : set;
  }

  bool get _isEmpty => thumb == null && card == null && large == null;

  @override
  bool operator ==(Object other) =>
      other is ImageVariantSet &&
      other.thumb == thumb &&
      other.card == card &&
      other.large == large &&
      other.blurhash == blurhash &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(thumb, card, large, blurhash, width, height);
}

/// The copy of [url] to download for [size], or [url] itself (unchanged, so a
/// relative path can still be resolved by the caller) when it has none.
String sizedImageUrl(String url, ImageSize size) {
  if (url.isEmpty) return url;
  return _registry[_keyOf(url)]?.urlFor(size) ?? url;
}

/// The blurred-preview code for [url], or null when the backend sent none.
String? imageBlurhash(String url) {
  if (url.isEmpty) return null;
  return _registry[_keyOf(url)]?.blurhash;
}

/// All copies known for [url], or null.
ImageVariantSet? imageVariantsOf(String url) =>
    url.isEmpty ? null : _registry[_keyOf(url)];

/// Reads every `…Variants` / `variants` field in an API reply (any shape:
/// maps, lists, nested). Never throws.
void recordImageVariants(Object? payload) {
  try {
    _walk(payload, 0);
  } catch (_) {
    // A reply we don't understand must never break the request.
  }
}

/// Loads the registry saved by an earlier launch. Entries already recorded
/// from a live reply win (they are newer). Never throws.
Future<void> loadSavedImageVariants() async {
  try {
    final f = imageVariantsFile();
    if (!await f.exists()) return;
    final decoded = jsonDecode(await f.readAsString());
    if (decoded is! Map) return;
    decoded.forEach((k, v) {
      final set = ImageVariantSet.fromJson(v);
      if (k is String && set != null) _registry.putIfAbsent(k, () => set);
    });
  } catch (_) {
    // A missing or damaged file only means pictures start from their originals
    // until the first reply arrives.
  }
}

/// Where the registry is kept between launches (next to the other caches).
@visibleForTesting
File Function() imageVariantsFile = () =>
    File('${Directory.systemTemp.path}/m4_image_variants.json');

/// How long after the last change the registry is written to disk.
@visibleForTesting
Duration imageVariantsSaveDelay = const Duration(seconds: 2);

/// Writes any pending change now (tests).
@visibleForTesting
Future<void> flushImageVariants() async {
  _saveTimer?.cancel();
  _saveTimer = null;
  await _save();
}

/// Forgets everything (tests).
@visibleForTesting
void resetImageVariants() {
  _registry.clear();
  _saveTimer?.cancel();
  _saveTimer = null;
  _dirty = false;
}

/// Insertion-ordered, so the oldest entries are dropped first past [_maxEntries].
final Map<String, ImageVariantSet> _registry = <String, ImageVariantSet>{};
const int _maxEntries = 5000;
const int _maxDepth = 64;
Timer? _saveTimer;
bool _dirty = false;

/// The same picture reaches the app as `/uploads/media/<file>`, as
/// `https://<api host>/uploads/media/<file>` and as the bucket's
/// `<kMediaBucketBase><file>`; all three share one key.
String _keyOf(String url) {
  final s = url.trim();
  const media = '/uploads/media/';
  final i = s.indexOf(media);
  if (i >= 0) return 'media:${_withoutQuery(s.substring(i + media.length))}';
  if (s.startsWith('uploads/media/')) {
    return 'media:${_withoutQuery(s.substring('uploads/media/'.length))}';
  }
  if (s.startsWith(kMediaBucketBase)) {
    return 'media:${_withoutQuery(s.substring(kMediaBucketBase.length))}';
  }
  return s;
}

String _withoutQuery(String s) {
  final q = s.indexOf(RegExp(r'[?#]'));
  return q < 0 ? s : s.substring(0, q);
}

void _walk(Object? node, int depth) {
  if (depth > _maxDepth) return;
  if (node is List) {
    for (final e in node) {
      _walk(e, depth + 1);
    }
    return;
  }
  if (node is! Map) return;
  for (final entry in node.entries) {
    final key = entry.key;
    final value = entry.value;
    if (key == 'variants') {
      // A picture object: {url, variants, blurhash, width, height}.
      _record(node['url'], value, outer: node);
    } else if (key is String &&
        key.length > 'Variants'.length &&
        key.endsWith('Variants')) {
      final original = node[key.substring(0, key.length - 'Variants'.length)];
      if (value is List && original is List) {
        for (var i = 0; i < value.length && i < original.length; i++) {
          _record(original[i], value[i]);
        }
      } else if (value is Map) {
        _record(original, value);
      }
    }
    if (value is Map || value is List) _walk(value, depth + 1);
  }
}

void _record(Object? original, Object? variants, {Map? outer}) {
  if (variants is! Map) return;
  final url = mediaUrlOf(original);
  if (url.isEmpty || url.startsWith('data:')) return;
  final set = ImageVariantSet(
    thumb: _httpOrNull(variants['thumb']),
    card: _httpOrNull(variants['card']),
    large: _httpOrNull(variants['large']),
    blurhash:
        _textOrNull(variants['blurhash']) ?? _textOrNull(outer?['blurhash']),
    width: _intOrNull(variants['width']) ?? _intOrNull(outer?['width']),
    height: _intOrNull(variants['height']) ?? _intOrNull(outer?['height']),
  );
  if (set._isEmpty) return;
  final key = _keyOf(url);
  if (_registry[key] == set) return;
  _registry.remove(key); // re-insert as the newest
  _registry[key] = set;
  while (_registry.length > _maxEntries) {
    _registry.remove(_registry.keys.first);
  }
  _dirty = true;
  _saveTimer ??= Timer(imageVariantsSaveDelay, () {
    _saveTimer = null;
    unawaited(_save());
  });
}

Future<void> _save() async {
  if (!_dirty) return;
  _dirty = false;
  try {
    await imageVariantsFile().writeAsString(
      jsonEncode({for (final e in _registry.entries) e.key: e.value.toJson()}),
    );
  } catch (_) {
    // Best effort: the next reply records everything again.
  }
}

String? _httpOrNull(dynamic v) {
  final s = v is String ? v.trim() : '';
  return s.startsWith('http') ? s : null;
}

String? _textOrNull(dynamic v) {
  final s = v is String ? v.trim() : '';
  return s.isEmpty ? null : s;
}

int? _intOrNull(dynamic v) => v is num ? v.toInt() : int.tryParse('$v');
